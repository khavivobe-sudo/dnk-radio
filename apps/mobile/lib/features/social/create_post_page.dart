import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../chat/dm_api.dart';
import '../chat/dm_recorder.dart';
import '../common/dnk_ui.dart';
import 'decree147_gate.dart';
import 'feed_super_widgets.dart';
import 'mention_suggestions.dart';

enum _PostAspect {
  square('1:1', 1.0),
  portrait('4:5', 4 / 5),
  original('Gốc', 4 / 3);

  const _PostAspect(this.label, this.ratio);

  final String label;
  final double ratio;
}

class _PendingPostImage {
  _PendingPostImage({
    required this.bytes,
    required this.mimeType,
    required this.name,
  });

  final Uint8List bytes;
  final String mimeType;
  final String name;
  String? uploadedUrl;
}

/// Composer: text, mood, visibility, poll, voice clip, and up to 4 local
/// images uploaded only on Submit (preventing orphaned uploads).
class CreatePostPage extends StatefulWidget {
  const CreatePostPage({super.key});

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  static const int _maxImages = 4;

  static const List<String> _moods = [
    'neutral',
    'happy',
    'chill',
    'love',
    'sad',
    'angry',
  ];

  final TextEditingController _content = TextEditingController();
  final List<_PendingPostImage> _images = [];
  _PostAspect _aspect = _PostAspect.square;
  String _mood = 'neutral';

  /// v5.1.0 — `public` or `followers`.
  String _visibility = 'public';
  bool _submitting = false;
  bool _pickingImages = false;
  int _uploadedCount = 0;

  // v6.4 — Radio Voice-Note attachment on Community posts
  late final VoiceRecorder _recorder = createVoiceRecorder();
  bool _recordingVoice = false;
  bool _voiceStarting = false;
  bool _voiceStopping = false;
  bool _uploadingVoice = false;
  int _voiceSeconds = 0;
  Timer? _voiceTimer;
  String? _voiceUrl;
  int _voiceDurationMs = 0;

  // v6.4 — Interactive Poll builder directly inside CreatePostPage
  bool _showPollBuilder = false;
  final TextEditingController _pollQuestion = TextEditingController();
  final List<TextEditingController> _pollOptions = [
    TextEditingController(),
    TextEditingController(),
  ];
  int _pollDurationHours = 24;

  static const List<String> _quickTags = [
    '#TamSuDem',
    '#HatLive',
    '#RadioChill',
    '#ChuaLanh',
    '#GocNho',
  ];

  @override
  void dispose() {
    _voiceTimer?.cancel();
    unawaited(_recorder.cancel());
    _content.dispose();
    _pollQuestion.dispose();
    for (final c in _pollOptions) {
      c.dispose();
    }
    super.dispose();
  }

  String _mimeFor(String name, String? hinted) {
    if (hinted != null && hinted.isNotEmpty) return hinted;
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  void _appendHashtag(String tag) {
    Haptics.tap();
    final current = _content.text;
    if (current.contains(tag)) return;
    final spacer =
        current.isEmpty || current.endsWith(' ') || current.endsWith('\n')
        ? ''
        : ' ';
    _content.text = '$current$spacer$tag ';
    _content.selection = TextSelection.collapsed(offset: _content.text.length);
  }

  Future<void> _cancelVoiceRecord() async {
    if (!_recordingVoice || _voiceStopping) return;
    _voiceStopping = true;
    _voiceTimer?.cancel();
    _voiceTimer = null;
    if (mounted) {
      setState(() {
        _recordingVoice = false;
        _voiceSeconds = 0;
      });
    }
    try {
      await _recorder.cancel();
    } catch (_) {
      // ignore recorder teardown failure
    } finally {
      _voiceStopping = false;
    }
  }

  Future<void> _toggleVoiceRecord() async {
    if (_uploadingVoice || _voiceStarting || _voiceStopping) return;
    Haptics.impact();
    if (!_recordingVoice) {
      if (!isVoiceRecordingSupported) {
        if (mounted) {
          showSnack(
            context,
            'Trình duyệt chưa hỗ trợ ghi âm trực tiếp — hãy dùng ứng dụng Android/iOS.',
            isError: true,
          );
        }
        return;
      }
      _voiceStarting = true;
      try {
        if (!kIsWeb && !hasVoiceRecorderOverride) {
          final status = await Permission.microphone.request();
          if (!status.isGranted) {
            if (mounted) {
              showSnack(
                context,
                'Cần cấp quyền Micro để ghi âm Radio Clip.',
                isError: true,
              );
            }
            return;
          }
        }
        await _recorder.start();
        if (!mounted) {
          unawaited(_recorder.cancel());
          return;
        }
        setState(() {
          _recordingVoice = true;
          _voiceSeconds = 0;
        });
        _voiceTimer?.cancel();
        _voiceTimer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted || !_recordingVoice) {
            t.cancel();
            return;
          }
          setState(() => _voiceSeconds++);
          if (_voiceSeconds >= 60) {
            t.cancel();
            unawaited(_toggleVoiceRecord());
          }
        });
      } catch (e) {
        unawaited(_recorder.cancel());
        if (mounted) {
          final unsupported = e is UnsupportedError || kIsWeb;
          showSnack(
            context,
            unsupported
                ? 'Thiết bị này chưa hỗ trợ ghi âm trực tiếp.'
                : 'Không mở được micro để ghi âm.',
            isError: true,
          );
        }
      } finally {
        _voiceStarting = false;
      }
      return;
    }

    _voiceStopping = true;
    _voiceTimer?.cancel();
    _voiceTimer = null;
    final recordedSec = _voiceSeconds;
    setState(() {
      _recordingVoice = false;
      _uploadingVoice = true;
    });
    try {
      final clip = await _recorder.stop();
      if (!mounted) return;
      if (clip == null || clip.bytes.isEmpty) {
        showSnack(context, 'Đoạn ghi âm quá ngắn.', isError: true);
        return;
      }
      final url = await DmApi(context.api).uploadMedia(
        bytes: clip.bytes,
        mimeType: clip.mimeType,
      );
      if (!mounted) return;
      final durationMs = clip.durationMs > 0
          ? clip.durationMs
          : (recordedSec.clamp(1, 60)) * 1000;
      setState(() {
        _voiceUrl = url;
        _voiceDurationMs = durationMs;
      });
      showSnack(
        context,
        'Đã đính kèm Radio Clip giọng nói (${(durationMs / 1000).round().clamp(1, 60)}s)!',
      );
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        'Không tải được đoạn ghi âm: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    } finally {
      _voiceStopping = false;
      if (mounted && _uploadingVoice) {
        setState(() => _uploadingVoice = false);
      }
    }
  }

  Map<String, dynamic>? _buildPollPayload() {
    if (!_showPollBuilder) return null;
    final question = _pollQuestion.text.trim();
    final options = _pollOptions
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (question.isEmpty && options.isEmpty) return null;
    if (question.isEmpty || options.length < 2) {
      showSnack(
        context,
        'Bình chọn cần câu hỏi và ít nhất 2 lựa chọn.',
        isError: true,
      );
      return const {'__invalid__': true};
    }
    return <String, dynamic>{
      'question': question,
      'options': options,
      'durationHours': _pollDurationHours,
    };
  }

  Future<void> _pickImages() async {
    final remaining = _maxImages - _images.length;
    if (remaining <= 0) {
      showSnack(
        context,
        'Tối đa $_maxImages ảnh cho mỗi bài viết.',
        isError: true,
      );
      return;
    }
    if (_pickingImages) return;
    Haptics.tap();
    setState(() => _pickingImages = true);
    try {
      final picker = ImagePicker();
      List<XFile> picked = const [];
      try {
        picked = await picker.pickMultiImage(
          maxWidth: 1600,
          imageQuality: 88,
          requestFullMetadata: false,
          limit: remaining > 1 ? remaining : null,
        );
      } catch (_) {
        // Fallback to single image pick on web/older platforms.
        final single = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 88,
          requestFullMetadata: false,
        );
        if (single != null) picked = [single];
      }
      if (picked.isEmpty || !mounted) return;
      final added = <_PendingPostImage>[];
      for (final file in picked.take(remaining)) {
        final bytes = await file.readAsBytes();
        added.add(
          _PendingPostImage(
            bytes: Uint8List.fromList(bytes),
            mimeType: _mimeFor(file.name, file.mimeType),
            name: file.name,
          ),
        );
      }
      if (!mounted) return;
      setState(() => _images.addAll(added));
      if (picked.length > remaining) {
        showSnack(context, 'Đã chọn tối đa $_maxImages ảnh.');
      }
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        'Không chọn được ảnh: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _pickingImages = false);
    }
  }

  void _moveImage(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _images.length) return;
    Haptics.tap();
    setState(() {
      final item = _images.removeAt(index);
      _images.insert(target, item);
    });
  }

  void _removeImage(int index) {
    Haptics.tap();
    setState(() => _images.removeAt(index));
  }

  Future<void> _submit() async {
    final poll = _buildPollPayload();
    if (poll != null && poll['__invalid__'] == true) return;

    final rawText = _content.text.trim();
    final finalContent = (_voiceUrl != null && _voiceUrl!.isNotEmpty)
        ? PostVoiceNote.encode(
            text: rawText,
            voiceUrl: _voiceUrl!,
            durationMs: _voiceDurationMs,
          )
        : rawText;

    if (finalContent.isEmpty && _images.isEmpty && poll == null) {
      showSnack(
        context,
        'Hãy viết nội dung, thêm ảnh, ghi âm giọng nói hoặc tạo bình chọn.',
        isError: true,
      );
      return;
    }
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _uploadedCount = _images.where((i) => i.uploadedUrl != null).length;
    });
    try {
      final uploadedUrls = <String>[];
      for (final item in _images) {
        if (item.uploadedUrl == null) {
          final uploaded = await context.api.uploadImage(
            bytes: item.bytes,
            mimeType: item.mimeType,
            purpose: 'post',
          );
          item.uploadedUrl = uploaded.url;
          if (!mounted) return;
          setState(() => _uploadedCount++);
        }
        uploadedUrls.add(item.uploadedUrl!);
      }

      final post = await context.api.createPost(
        content: finalContent,
        imageUrls: uploadedUrls.isEmpty ? null : uploadedUrls,
        mood: _mood,
        visibility: _visibility,
        poll: poll,
      );
      if (!mounted) return;
      Haptics.impact();
      Navigator.of(context).pop(post);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (await handleDecree147Error(context, e)) return;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnack(
        context,
        'Không đăng được bài viết: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    } finally {
      if (mounted && _submitting) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uploadingImages = _submitting && _images.isNotEmpty;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        title: const Text('Tạo bài viết'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: SizedBox(
                width: 104,
                child: PrimaryButton(
                  label: 'Đăng',
                  height: 38,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (uploadingImages)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              color: DnkColors.surface2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _uploadedCount < _images.length
                        ? 'Đang tải ảnh ${_uploadedCount + 1}/${_images.length}…'
                        : 'Đang đăng bài viết…',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _images.isEmpty
                          ? null
                          : (_uploadedCount / _images.length).clamp(0.05, 1.0),
                      minHeight: 4,
                      backgroundColor: DnkColors.surface3,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        DnkColors.goldBright,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                DnkSpacing.lg,
                DnkSpacing.sm,
                DnkSpacing.lg,
                30,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _content,
                    autofocus: true,
                    maxLines: 8,
                    minLines: 4,
                    maxLength: 1000,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15,
                      height: 1.55,
                      color: DnkColors.textPrimary,
                    ),
                    cursorColor: DnkColors.gold,
                    decoration: const InputDecoration(
                      hintText:
                          'Bạn đang nghe gì, cảm thấy thế nào? Chia sẻ với cả nhà…',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      counterStyle: TextStyle(
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  MentionSuggestions(controller: _content, api: context.api),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in _quickTags)
                        GestureDetector(
                          onTap: () => _appendHashtag(tag),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: DnkColors.surface2,
                              borderRadius: BorderRadius.circular(
                                DnkRadius.pill,
                              ),
                              border: Border.all(color: DnkColors.borderSoft),
                            ),
                            child: Text(
                              tag,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // --------------------------------------------- Multi-image strip
                  FieldLabel(
                    'Hình ảnh',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final ratio in _PostAspect.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: GestureDetector(
                              onTap: () {
                                Haptics.tap();
                                setState(() => _aspect = ratio);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _aspect == ratio
                                      ? DnkColors.gold.withValues(alpha: 0.2)
                                      : DnkColors.surface2,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: _aspect == ratio
                                        ? DnkColors.gold
                                        : DnkColors.borderSoft,
                                  ),
                                ),
                                child: Text(
                                  ratio.label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: _aspect == ratio
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: _aspect == ratio
                                        ? DnkColors.goldBright
                                        : DnkColors.textTertiary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        Text(
                          '${_images.length}/$_maxImages',
                          style: const TextStyle(
                            fontSize: 11,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 132,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      children: [
                        for (var i = 0; i < _images.length; i++)
                          _buildImageItem(i),
                        if (_images.length < _maxImages)
                          GestureDetector(
                            onTap: _pickingImages || _submitting
                                ? null
                                : _pickImages,
                            child: Container(
                              width: 104,
                              height: 126,
                              decoration: BoxDecoration(
                                color: DnkColors.surface2,
                                borderRadius: BorderRadius.circular(
                                  DnkRadius.md,
                                ),
                                border: Border.all(color: DnkColors.border),
                              ),
                              child: _pickingImages
                                  ? const Center(
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: DnkColors.gold,
                                        ),
                                      ),
                                    )
                                  : const Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.add_photo_alternate_outlined,
                                          size: 26,
                                          color: DnkColors.gold,
                                        ),
                                        SizedBox(height: 6),
                                        Text(
                                          'Chọn nhiều ảnh',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: DnkColors.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Super-App Creator Toolbar: Voice Radio Clip + Interactive Poll
                  Row(
                    children: [
                      Expanded(
                        child: _CreatorToolButton(
                          label: _recordingVoice
                              ? 'Dừng ghi (${_voiceSeconds}s)'
                              : _uploadingVoice
                              ? 'Đang tải âm thanh…'
                              : _voiceUrl != null
                              ? 'Ghi âm lại (${(_voiceDurationMs / 1000).round()}s)'
                              : 'Đính kèm Giọng nói',
                          icon: _recordingVoice
                              ? Icons.stop_circle_rounded
                              : Icons.mic_rounded,
                          danger: _recordingVoice,
                          onPressed: _uploadingVoice
                              ? null
                              : _toggleVoiceRecord,
                        ),
                      ),
                      if (_recordingVoice) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 40,
                          height: 44,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            tooltip: 'Huỷ ghi âm',
                            onPressed: _cancelVoiceRecord,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: _CreatorToolButton(
                          label: _showPollBuilder
                              ? 'Ẩn bình chọn'
                              : 'Tạo Bình chọn',
                          icon: Icons.poll_outlined,
                          onPressed: () {
                            Haptics.tap();
                            setState(
                              () => _showPollBuilder = !_showPollBuilder,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_voiceUrl != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: DnkColors.gold.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.graphic_eq_rounded,
                            color: DnkColors.goldBright,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Đã đính kèm Radio Clip giọng nói (${(_voiceDurationMs / 1000).round()} giây)',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() {
                              _voiceUrl = null;
                              _voiceDurationMs = 0;
                            }),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: DnkColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_showPollBuilder) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.poll_rounded,
                                size: 16,
                                color: DnkColors.goldBright,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Bình chọn cộng đồng',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: DnkColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _pollQuestion,
                            maxLength: 200,
                            decoration: const InputDecoration(
                              hintText: 'Đặt câu hỏi bình chọn…',
                              counterText: '',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < _pollOptions.length; i++) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _pollOptions[i],
                                    maxLength: 80,
                                    decoration: InputDecoration(
                                      hintText: 'Lựa chọn ${i + 1}',
                                      counterText: '',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                if (_pollOptions.length > 2)
                                  IconButton(
                                    onPressed: () {
                                      setState(() {
                                        _pollOptions.removeAt(i).dispose();
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      size: 18,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                          ],
                          if (_pollOptions.length < 4)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () {
                                  setState(
                                    () => _pollOptions.add(
                                      TextEditingController(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('Thêm lựa chọn'),
                              ),
                            ),
                          Row(
                            children: [
                              const Text(
                                'Thời hạn:',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              for (final hrs in const [24, 72, 168])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(
                                      hrs == 24
                                          ? '1 ngày'
                                          : hrs == 72
                                          ? '3 ngày'
                                          : '7 ngày',
                                    ),
                                    selected: _pollDurationHours == hrs,
                                    onSelected: (_) => setState(
                                      () => _pollDurationHours = hrs,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const GoldHairline(
                    margin: EdgeInsets.symmetric(vertical: 14),
                  ),
                  const FieldLabel('Tâm trạng hôm nay'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mood in _moods)
                        FilterPill(
                          label:
                              '${MoodChip.resolve(mood).emoji} ${MoodChip.resolve(mood).label}',
                          selected: _mood == mood,
                          onTap: () {
                            Haptics.tap();
                            setState(() => _mood = mood);
                          },
                          compact: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const FieldLabel('Ai được xem'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterPill(
                        label: 'Mọi người',
                        selected: _visibility == 'public',
                        onTap: () {
                          Haptics.tap();
                          setState(() => _visibility = 'public');
                        },
                        compact: true,
                      ),
                      FilterPill(
                        label: 'Người theo dõi',
                        selected: _visibility == 'followers',
                        onTap: () {
                          Haptics.tap();
                          setState(() => _visibility = 'followers');
                        },
                        compact: true,
                      ),
                    ],
                  ),
                  if (_visibility == 'followers')
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 13,
                            color: DnkColors.gold,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Chỉ người đang theo dõi bạn mới đọc được bài này. '
                              'Người khác sẽ thấy thẻ khoá kèm nút theo dõi.',
                              style: TextStyle(
                                fontSize: 10.5,
                                height: 1.5,
                                color: DnkColors.textTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DnkColors.surface2.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(color: DnkColors.borderSoft),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: DnkColors.gold,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Nội dung đăng tải phải tuân thủ Quy tắc cộng đồng. '
                            'Bài viết vi phạm sẽ bị gỡ bởi Ban quản trị.',
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.55,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  PrimaryButton(
                    label: uploadingImages
                        ? 'Đang tải lên…'
                        : 'Đăng bài viết',
                    icon: Icons.send_rounded,
                    loading: _submitting,
                    onPressed: _submitting ? null : _submit,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Bạn đang chia sẻ với tư cách người dùng DNK Radio.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      color: DnkColors.textTertiary.withValues(alpha: 0.8),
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

  Widget _buildImageItem(int index) {
    final item = _images[index];
    final width = (104 * _aspect.ratio).clamp(84.0, 140.0);
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    child: Image.memory(item.bytes, fit: BoxFit.cover),
                  ),
                  Positioned(
                    left: 5,
                    top: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: _submitting ? null : () => _removeImage(index),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: index > 0 && !_submitting
                      ? () => _moveImage(index, -1)
                      : null,
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: 18,
                    color: index > 0
                        ? DnkColors.textSecondary
                        : DnkColors.textTertiary.withValues(alpha: 0.3),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: index < _images.length - 1 && !_submitting
                      ? () => _moveImage(index, 1)
                      : null,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: index < _images.length - 1
                        ? DnkColors.textSecondary
                        : DnkColors.textTertiary.withValues(alpha: 0.3),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatorToolButton extends StatelessWidget {
  const _CreatorToolButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final fg = danger ? DnkColors.danger : DnkColors.goldBright;
    return Material(
      color: danger
          ? DnkColors.danger.withValues(alpha: 0.14)
          : DnkColors.surface2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Opacity(
          opacity: disabled ? 0.55 : 1.0,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: danger
                    ? DnkColors.danger.withValues(alpha: 0.55)
                    : DnkColors.borderSoft,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: danger ? DnkColors.danger : DnkColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
