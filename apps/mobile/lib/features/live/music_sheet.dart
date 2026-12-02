import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import 'live_room_controller.dart';
import 'live_music_controller.dart' show LiveMusicController, RoomMusicState, formatTrackTime;

/// Bottom sheet "Nhạc nền phòng" — the R2 feature surface.
///
/// The owner's ask was "trong phòng live hơi chán, hãy thêm gì đó kiểu có 1 mục
/// chọn nhạc nền từ trong điện thoại của người đó", so the DJ's path is a single
/// big button: pick a file → it uploads → the whole room hears it, synchronised.
///
/// What each role sees:
///  * **DJ/admin** — pick a track, then a player bar with play/pause, seek,
///    room volume and stop;
///  * **listener** — `Đang phát: <tên>`, a personal volume slider and a local
///    on/off switch (their own device only — never the room's).
Future<void> showMusicSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _MusicSheet(controller: controller),
  );
}

/// What the DJ picked, before it is uploaded.
class _PickedTrack {
  const _PickedTrack({
    required this.name,
    required this.bytes,
    required this.mimeType,
    this.durationMs = 0,
  });

  final String name;
  final Uint8List bytes;
  final String mimeType;
  final int durationMs;

  String get sizeLabel {
    final mb = bytes.length / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = bytes.length / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }

  String get durationLabel => durationMs > 0 ? formatTrackTime(durationMs) : '—';
}

class _MusicSheet extends StatefulWidget {
  const _MusicSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_MusicSheet> createState() => _MusicSheetState();
}

class _MusicSheetState extends State<_MusicSheet> {
  /// The file the DJ chose but has not published yet.
  _PickedTrack? _picked;
  bool _picking = false;
  bool _uploading = false;
  double _progress = 0;
  String? _error;

  /// Guards `setState` after the sheet has been dismissed mid-upload.
  bool _mounted = true;

  /// The music controller is owned by the room; the sheet only reads it.
  LiveMusicController get _music => widget.controller.music;

  @override
  void dispose() {
    _mounted = false;
    super.dispose();
  }

  // ------------------------------------------------------------------ picking
  /// Opens the system audio picker and reads the duration.
  ///
  /// Duration comes from decoding the bytes with a *throwaway* [AudioPlayer]:
  /// `file_picker` does not report it, and using the room's player would stop
  /// the song that is currently playing. The probe is best-effort — an
  /// undecodable file still uploads, the server just stores `durationMs: 0` and
  /// the player bar shows an indeterminate line instead of a wrong length.
  Future<void> _pick() async {
    if (_picking || _uploading) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      // `file_picker` 13.x exposes a static `pickFiles` (there is no
      // `FilePicker.platform` singleton any more — the old call would not
      // compile against the version actually pinned in pubspec.yaml).
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Chọn nhạc nền',
        type: FileType.audio,
      );
      if (!_mounted) return;
      final file = files.isEmpty ? null : files.first;
      if (file == null) {
        setState(() => _picking = false);
        return;
      }
      final bytes = await file.readAsBytes();
      if (!_mounted) return;
      if (bytes.isEmpty) {
        setState(() {
          _picking = false;
          _error = 'Không đọc được tệp này. Hãy chọn tệp khác.';
        });
        return;
      }
      // Client-side ceiling matches the server's `MAX_MUSIC_UPLOAD_MB` default.
      // Checking here saves a 15 MB upload that is going to be rejected anyway.
      const maxBytes = 15 * 1024 * 1024;
      if (bytes.length > maxBytes) {
        setState(() {
          _picking = false;
          _error = 'Tệp quá lớn (${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB). '
              'Chọn bản nhạc dưới 15 MB.';
        });
        return;
      }
      final mime = _mimeForName(file.name, file.extension);
      final durationMs = await _probeDuration(bytes, mime);
      if (!_mounted) return;
      setState(() {
        _picking = false;
        _picked = _PickedTrack(
          name: _titleFor(file.name),
          bytes: bytes,
          mimeType: mime,
          durationMs: durationMs,
        );
      });
    } on PlatformException catch (e) {
      // The picker itself can fail (permission revoked, unsupported platform).
      if (!_mounted) return;
      setState(() {
        _picking = false;
        _error = 'Không mở được trình chọn nhạc: ${e.message ?? e.code}';
      });
    } catch (e) {
      if (!_mounted) return;
      setState(() {
        _picking = false;
        _error = 'Không chọn được tệp: $e';
      });
    }
  }

  /// Reads the duration of [bytes] without disturbing the room's player.
  Future<int> _probeDuration(Uint8List bytes, String mime) async {
    AudioPlayer? probe;
    StreamSubscription<Duration>? sub;
    try {
      probe = AudioPlayer(playerId: 'dnk-music-probe');
      final completer = Completer<int>();
      sub = probe.onDurationChanged.listen((d) {
        if (!completer.isCompleted && d.inMilliseconds > 0) {
          completer.complete(d.inMilliseconds);
        }
      });
      await probe.setSourceBytes(bytes, mimeType: mime);
      // Some platforms only report the duration after the decoder is primed.
      final duration = await completer.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => 0,
      );
      return duration;
    } catch (_) {
      return 0;
    } finally {
      await sub?.cancel();
      try {
        await probe?.dispose();
      } catch (_) {
        // ignore
      }
    }
  }

  static String _mimeForName(String name, String? extension) {
    final ext = (extension ?? name.split('.').last).toLowerCase();
    switch (ext) {
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
      case 'mp4':
        return 'audio/mp4';
      case 'aac':
        return 'audio/aac';
      case 'wav':
        return 'audio/wav';
      case 'ogg':
      case 'oga':
        return 'audio/ogg';
      case 'webm':
        return 'audio/webm';
      default:
        return 'audio/mpeg';
    }
  }

  /// A human title from the file name: strip the extension, keep the rest.
  static String _titleFor(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final trimmed = base.replaceAll(RegExp(r'[_]+'), ' ').trim();
    return trimmed.isEmpty ? 'Nhạc nền' : trimmed;
  }

  // ------------------------------------------------------------------ publishing
  Future<void> _publish() async {
    final picked = _picked;
    if (picked == null || _uploading) return;
    final api = context.api;
    setState(() {
      _uploading = true;
      _progress = 0;
      _error = null;
    });
    try {
      final media = await api.uploadMusic(
        bytes: picked.bytes,
        mimeType: picked.mimeType,
        onProgress: (p) {
          if (!_mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!_mounted) return;
      final url = api.absoluteUrl(media.url);
      if (url.isEmpty) {
        setState(() {
          _uploading = false;
          _error = 'Máy chủ không trả về đường dẫn tệp. Thử lại nhé.';
        });
        return;
      }
      final state = await widget.controller.setRoomMusic(
        mediaUrl: url,
        title: picked.name,
        durationMs: picked.durationMs > 0 ? picked.durationMs : null,
      );
      if (!_mounted) return;
      setState(() {
        _uploading = false;
        _picked = null;
        _progress = 0;
        if (state == null) _error = 'Không đặt được nhạc nền cho phòng.';
      });
      if (state != null) Haptics.impact();
    } on ApiException catch (e) {
      if (!_mounted) return;
      setState(() {
        _uploading = false;
        _error = _friendlyUploadError(e);
      });
    } catch (e) {
      if (!_mounted) return;
      setState(() {
        _uploading = false;
        _error = 'Tải nhạc lên thất bại: $e';
      });
    }
  }

  /// Turns the server's error codes into something a DJ can act on.
  String _friendlyUploadError(ApiException e) {
    if (e.statusCode == 413) return 'Tệp quá lớn để tải lên. Chọn bản nhạc dưới 15 MB.';
    final msg = e.message.toLowerCase();
    if (msg.contains('vượt quá')) return 'Tệp vượt quá giới hạn dung lượng. Chọn bản nhạc dưới 15 MB.';
    if (msg.contains('âm thanh') || msg.contains('định dạng')) {
      return 'Định dạng không hỗ trợ. Dùng mp3, m4a, aac, wav hoặc ogg.';
    }
    return e.friendly;
  }

  // ------------------------------------------------------------------ transport
  Future<void> _togglePlay() async {
    final state = _music.state;
    if (state == null) return;
    Haptics.tap();
    await widget.controller.controlRoomMusic(
      action: state.playing ? 'pause' : 'resume',
    );
  }

  Future<void> _seekTo(double fraction) async {
    final state = _music.state;
    if (state == null || !state.hasKnownDuration) return;
    final target = (state.durationMs * fraction.clamp(0.0, 1.0)).round();
    await widget.controller.seekRoomMusic(target);
  }

  Future<void> _setRoomVolume(double volume) async {
    await widget.controller.controlRoomMusic(action: 'volume', volume: volume);
  }

  Future<void> _stop() async {
    final confirmed = await confirmDialog(
      context,
      title: 'Tắt nhạc nền?',
      message: 'Cả phòng sẽ không còn nghe nhạc nền nữa.',
      confirmLabel: 'Tắt nhạc',
      destructive: true,
    );
    if (!confirmed) return;
    await widget.controller.stopRoomMusic();
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isDj = controller.isDj || controller.isAdmin;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: AnimatedBuilder(
          animation: _music,
          builder: (context, _) {
            final state = _music.state;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(context),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_error != null) ...[
                          _ErrorNote(message: _error!, onDismiss: () => setState(() => _error = null)),
                          const SizedBox(height: 12),
                        ],
                        if (isDj)
                          _DjSection(
                            picked: _picked,
                            uploading: _uploading,
                            picking: _picking,
                            progress: _progress,
                            onPick: _pick,
                            onPublish: _publish,
                            onClear: _uploading ? null : () => setState(() => _picked = null),
                            hasTrack: state != null,
                          )
                        else
                          _ListenerSection(state: state),
                        if (state != null) ...[
                          const SizedBox(height: 16),
                          _PlayerBar(
                            state: state,
                            music: _music,
                            isDj: isDj,
                            onTogglePlay: _togglePlay,
                            onSeek: _seekTo,
                            onRoomVolume: _setRoomVolume,
                            onStop: _stop,
                          ),
                          const SizedBox(height: 14),
                          _LocalControls(music: _music),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
      child: Row(
        children: [
          const Icon(Icons.music_note_rounded, size: 18, color: DnkColors.gold),
          const SizedBox(width: 8),
          GoldText('Nhạc nền phòng', style: AppTheme.marcellus(13, color: DnkColors.gold)),
          const Spacer(),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 20),
            tooltip: 'Đóng',
          ),
        ],
      ),
    );
  }
}

// ============================================================================ DJ
class _DjSection extends StatelessWidget {
  const _DjSection({
    required this.picked,
    required this.uploading,
    required this.picking,
    required this.progress,
    required this.onPick,
    required this.onPublish,
    required this.onClear,
    required this.hasTrack,
  });

  final _PickedTrack? picked;
  final bool uploading;
  final bool picking;
  final double progress;
  final VoidCallback onPick;
  final VoidCallback onPublish;
  final VoidCallback? onClear;
  final bool hasTrack;

  @override
  Widget build(BuildContext context) {
    final track = picked;
    if (track == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PrimaryButton(
            label: picking ? 'Đang mở trình chọn…' : 'Chọn nhạc từ điện thoại',
            icon: Icons.library_music_rounded,
            loading: picking,
            onPressed: picking || uploading ? null : onPick,
          ),
          const SizedBox(height: 10),
          Text(
            hasTrack
                ? 'Chọn bài khác sẽ thay bài đang phát cho cả phòng.'
                : 'Bài hát sẽ phát cho mọi người trong phòng, đồng bộ theo nhịp của bạn.',
            style: const TextStyle(fontSize: 11.5, height: 1.45, color: DnkColors.textTertiary),
          ),
          const SizedBox(height: 6),
          const Text(
            'Hỗ trợ mp3, m4a, aac, wav, ogg · tối đa 15 MB.',
            style: TextStyle(fontSize: 11.5, height: 1.45, color: DnkColors.textTertiary),
          ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  gradient: DnkColors.goldGradient,
                ),
                child: const Icon(Icons.audiotrack_rounded, size: 20, color: DnkColors.textOnGold),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.sizeLabel} · ${track.durationLabel}',
                      style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              ),
              if (!uploading)
                IconButton(
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Bỏ chọn',
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (uploading) ...[
            const SizedBox(height: 12),
            GoldProgressBar(value: progress, height: 5),
            const SizedBox(height: 6),
            Text(
              progress >= 1
                  ? 'Đang đặt nhạc cho phòng…'
                  : 'Đang tải lên… ${(progress * 100).round()}%',
              style: const TextStyle(fontSize: 11, color: DnkColors.textSecondary),
            ),
          ] else ...[
            const SizedBox(height: 12),
            PrimaryButton(
              label: hasTrack ? 'Phát cho cả phòng' : 'Phát nhạc này',
              icon: Icons.play_circle_fill_rounded,
              height: 46,
              onPressed: onPublish,
            ),
            const SizedBox(height: 8),
            SecondaryButton(
              label: 'Chọn tệp khác',
              icon: Icons.folder_open_rounded,
              height: 42,
              onPressed: onPick,
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================ listener
class _ListenerSection extends StatelessWidget {
  const _ListenerSection({required this.state});

  final RoomMusicState? state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (s == null) {
      return const EmptyState(
        compact: true,
        icon: Icons.music_off_rounded,
        title: 'Chưa có nhạc nền',
        message: 'Khi DJ chọn một bài từ điện thoại, cả phòng sẽ cùng nghe.',
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DnkRadius.sm),
              gradient: DnkColors.goldGradient,
            ),
            child: const Icon(Icons.graphic_eq_rounded, size: 20, color: DnkColors.textOnGold),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Đang phát',
                  style: TextStyle(fontSize: 10.5, letterSpacing: 0.8, color: DnkColors.textTertiary),
                ),
                const SizedBox(height: 2),
                Text(
                  s.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                if (s.djName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'DJ ${s.djName}',
                    style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                  ),
                ],
              ],
            ),
          ),
          Icon(
            s.playing ? Icons.graphic_eq_rounded : Icons.pause_circle_outline_rounded,
            size: 22,
            color: s.playing ? DnkColors.gold : DnkColors.textTertiary,
          ),
        ],
      ),
    );
  }
}

// ============================================================================ player
class _PlayerBar extends StatelessWidget {
  const _PlayerBar({
    required this.state,
    required this.music,
    required this.isDj,
    required this.onTogglePlay,
    required this.onSeek,
    required this.onRoomVolume,
    required this.onStop,
  });

  final RoomMusicState state;
  final LiveMusicController music;
  final bool isDj;
  final Future<void> Function() onTogglePlay;
  final Future<void> Function(double fraction) onSeek;
  final Future<void> Function(double volume) onRoomVolume;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context) {
    final progress = music.progress;
    final position = music.positionMs;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  state.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              if (isDj)
                IconButton(
                  tooltip: 'Tắt nhạc nền',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onStop(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 20, color: DnkColors.danger),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (progress == null)
            // Unknown duration: an honest indeterminate line beats a fake bar.
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(3)),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: DnkColors.surface3,
                valueColor: AlwaysStoppedAnimation<Color>(DnkColors.gold),
              ),
            )
          else
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                activeTrackColor: DnkColors.gold,
                inactiveTrackColor: DnkColors.surface3,
                thumbColor: DnkColors.goldBright,
              ),
              child: Slider(
                value: progress,
                // Seeking is the DJ's job; a listener cannot move the room.
                onChanged: isDj ? (_) {} : null,
                onChangeEnd: isDj ? (v) => onSeek(v) : null,
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Text(
                  formatTrackTime(position),
                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                ),
                const Spacer(),
                Text(
                  state.hasKnownDuration ? formatTrackTime(state.durationMs) : '--:--',
                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (isDj)
                IconButton(
                  tooltip: state.playing ? 'Tạm dừng' : 'Tiếp tục',
                  onPressed: () => onTogglePlay(),
                  icon: Icon(
                    state.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                    size: 42,
                    color: DnkColors.gold,
                  ),
                )
              else
                const SizedBox(width: 4),
              Expanded(
                child: isDj
                    ? Row(
                        children: [
                          const Icon(Icons.volume_up_rounded, size: 17, color: DnkColors.textSecondary),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                activeTrackColor: DnkColors.gold,
                                inactiveTrackColor: DnkColors.surface3,
                                thumbColor: DnkColors.goldBright,
                              ),
                              child: Slider(
                                value: state.volume.clamp(0.0, 1.0),
                                onChanged: (_) {},
                                onChangeEnd: (v) => onRoomVolume(v),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${(state.volume * 100).round()}%',
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        state.playing ? 'Đang phát cùng cả phòng' : 'DJ đang tạm dừng',
                        style: const TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================ local controls
class _LocalControls extends StatelessWidget {
  const _LocalControls({required this.music});

  final LiveMusicController music;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile.adaptive(
            value: music.isEnabled,
            onChanged: (v) => music.setEnabledAndApply(v),
            activeThumbColor: DnkColors.gold,
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: Icon(
              music.isEnabled ? Icons.hearing_rounded : Icons.hearing_disabled_rounded,
              size: 19,
              color: music.isEnabled ? DnkColors.gold : DnkColors.textTertiary,
            ),
            title: const Text('Nghe nhạc nền trên máy tôi', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              'Chỉ đổi trên máy bạn — người khác vẫn nghe bình thường.',
              style: TextStyle(fontSize: 10.5, height: 1.35),
            ),
          ),
          Row(
            children: [
              const Icon(Icons.volume_mute_rounded, size: 16, color: DnkColors.textTertiary),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: DnkColors.moonDim,
                    inactiveTrackColor: DnkColors.surface3,
                    thumbColor: DnkColors.moon,
                  ),
                  child: Slider(
                    value: music.localVolume,
                    onChanged: (v) => music.setLocalVolume(v),
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  '${(music.localVolume * 100).round()}%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================ error
class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: DnkColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: DnkColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12, height: 1.4, color: DnkColors.textPrimary),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 16, color: DnkColors.textTertiary),
            visualDensity: VisualDensity.compact,
            tooltip: 'Bỏ qua',
          ),
        ],
      ),
    );
  }
}
