import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../chat/dm_api.dart';
import '../chat/dm_recorder.dart';
import '../common/dnk_ui.dart';
import 'feed_super_widgets.dart';
import 'mention_suggestions.dart';

/// Composer: text, mood and up to 4 uploaded photos. Pops with the created
/// [Post] so the feed can insert it instantly.
class CreatePostPage extends StatefulWidget {
  const CreatePostPage({super.key});

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  static const List<String> _moods = [
    'neutral',
    'happy',
    'chill',
    'love',
    'sad',
    'angry',
  ];

  final TextEditingController _content = TextEditingController();
  final List<String> _images = [];
  String _mood = 'neutral';
  /// v5.1.0 — `public` or `followers`.
  String _visibility = 'public';
  bool _submitting = false;
  bool _uploading = false;

  // v6.4 — Radio Voice-Note attachment on Community posts
  late final VoiceRecorder _recorder = createVoiceRecorder();
  bool _recordingVoice = false;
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

  void _appendHashtag(String tag) {
    Haptics.tap();
    final current = _content.text;
    if (current.contains(tag)) return;
    final spacer = current.isEmpty || current.endsWith(' ') || current.endsWith('\n')
        ? ''
        : ' ';
    _content.text = '$current$spacer$tag ';
    _content.selection = TextSelection.collapsed(offset: _content.text.length);
  }

  Future<void> _toggleVoiceRecord() async {
    if (_uploadingVoice) return;
    Haptics.impact();
    if (!_recordingVoice) {
      try {
        await _recorder.start();
      } catch (_) {
        if (mounted) {
          showSnack(context, 'Không mở được micro để ghi âm.', isError: true);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _recordingVoice = true;
        _voiceSeconds = 0;
      });
      _voiceTimer?.cancel();
      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() => _voiceSeconds++);
        if (_voiceSeconds >= 60) {
          unawaited(_toggleVoiceRecord());
        }
      });
      return;
    }

    _voiceTimer?.cancel();
    setState(() {
      _recordingVoice = false;
      _uploadingVoice = true;
    });
    final clip = await _recorder.stop();
    if (!mounted) return;
    if (clip == null) {
      setState(() => _uploadingVoice = false);
      showSnack(context, 'Đoạn ghi âm quá ngắn.', isError: true);
      return;
    }
    try {
      final url = await DmApi(context.api).uploadMedia(
        bytes: clip.bytes,
        mimeType: clip.mimeType,
      );
      if (!mounted) return;
      setState(() {
        _voiceUrl = url;
        _voiceDurationMs = (_voiceSeconds.clamp(1, 60)) * 1000;
        _uploadingVoice = false;
      });
      showSnack(context, 'Đã đính kèm Radio Clip giọng nói (${_voiceSeconds}s)!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingVoice = false);
      showSnack(context, 'Không tải được đoạn ghi âm: $e', isError: true);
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

  Future<void> _addImage() async {
    if (_images.length >= 4) {
      showSnack(context, 'Tối đa 4 ảnh cho mỗi bài viết.', isError: true);
      return;
    }
    Haptics.tap();
    setState(() => _uploading = true);
    try {
      final media = await pickAndUploadImage(context, purpose: 'post');
      if (media == null || !mounted) return;
      setState(() => _images.add(media.url));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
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
    setState(() => _submitting = true);
    try {
      final post = await context.api.createPost(
        content: finalContent,
        imageUrls: _images.isEmpty ? null : _images,
        mood: _mood,
        visibility: _visibility,
        poll: poll,
      );
      if (!mounted) return;
      Haptics.impact();
      Navigator.of(context).pop(post);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
      body: SingleChildScrollView(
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
              minLines: 5,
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
            // `@mention` autocomplete: hidden unless the caret sits inside a
            // `@partial` token, so the composer looks unchanged otherwise.
            MentionSuggestions(controller: _content, api: context.api),
            const SizedBox(height: 8),
            // Quick hashtag suggestions for instant discovery
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in _quickTags)
                  GestureDetector(
                    onTap: () => _appendHashtag(tag),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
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
            const SizedBox(height: 12),
            // Super-App Creator Toolbar: Voice Radio Clip + Interactive Poll
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: _recordingVoice
                        ? 'Dừng ghi (${_voiceSeconds}s)'
                        : _uploadingVoice
                        ? 'Đang tải âm thanh…'
                        : _voiceUrl != null
                        ? 'Ghi âm lại (${(_voiceDurationMs / 1000).round()}s)'
                        : 'Đính kèm Giọng nói',
                    icon: _recordingVoice ? Icons.stop_circle_rounded : Icons.mic_rounded,
                    danger: _recordingVoice,
                    onPressed: _uploadingVoice ? null : _toggleVoiceRecord,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SecondaryButton(
                    label: _showPollBuilder ? 'Ẩn bình chọn' : 'Tạo Bình chọn',
                    icon: Icons.poll_outlined,
                    onPressed: () {
                      Haptics.tap();
                      setState(() => _showPollBuilder = !_showPollBuilder);
                    },
                  ),
                ),
              ],
            ),
            if (_voiceUrl != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.graphic_eq_rounded, color: DnkColors.goldBright, size: 18),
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
                      icon: const Icon(Icons.close_rounded, size: 16, color: DnkColors.textSecondary),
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
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.poll_rounded, size: 16, color: DnkColors.goldBright),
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
                              icon: const Icon(Icons.remove_circle_outline, size: 18),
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
                            setState(() => _pollOptions.add(TextEditingController()));
                          },
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Thêm lựa chọn'),
                        ),
                      ),
                    Row(
                      children: [
                        const Text(
                          'Thời hạn:',
                          style: TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                        ),
                        const SizedBox(width: 8),
                        for (final hrs in const [24, 72, 168])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(hrs == 24 ? '1 ngày' : hrs == 72 ? '3 ngày' : '7 ngày'),
                              selected: _pollDurationHours == hrs,
                              onSelected: (_) => setState(() => _pollDurationHours = hrs),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const GoldHairline(margin: EdgeInsets.symmetric(vertical: 14)),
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
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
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
            FieldLabel(
              'Hình ảnh',
              trailing: Text(
                '${_images.length}/4',
                style: const TextStyle(
                  fontSize: 11,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
            SizedBox(
              height: 96,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < _images.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          RemoteImage(
                            url: _images[i],
                            width: 96,
                            height: 96,
                            radius: BorderRadius.circular(DnkRadius.md),
                          ),
                          Positioned(
                            top: -6,
                            right: -6,
                            child: GestureDetector(
                              onTap: () => setState(() => _images.removeAt(i)),
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: DnkColors.surface3,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: DnkColors.border),
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_images.length < 4)
                    GestureDetector(
                      onTap: _uploading ? null : _addImage,
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: DnkColors.surface2,
                          borderRadius: BorderRadius.circular(DnkRadius.md),
                          border: Border.all(color: DnkColors.border),
                        ),
                        child: _uploading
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
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 24,
                                    color: DnkColors.gold,
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'Thêm ảnh',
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
            const SizedBox(height: 26),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DnkColors.surface2.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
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
              label: 'Đăng bài viết',
              icon: Icons.send_rounded,
              loading: _submitting,
              onPressed: _submit,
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
    );
  }
}
