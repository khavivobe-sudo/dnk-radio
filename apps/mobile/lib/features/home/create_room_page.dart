import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../services/audio/media_engine_adapter.dart';
import '../common/dnk_ui.dart';
import '../social/v6_social_retention_widgets.dart';

/// DJ go-live flow: title, topic, audience cap and a gallery cover upload.
class CreateRoomPage extends StatefulWidget {
  const CreateRoomPage({super.key});

  @override
  State<CreateRoomPage> createState() => _CreateRoomPageState();
}

class _CreateRoomPageState extends State<CreateRoomPage> {
  static const List<String> _topics = [
    'Tâm sự đêm khuya',
    'Kể chuyện ma',
    'Acoustic/Hát live',
    'LGBT',
    'Học bài cùng nhau',
    'Nhạc cổ phong',
    'Bolero',
    'Chữa lành',
  ];

  final TextEditingController _title = TextEditingController();
  String? _topic;
  String? _coverUrl;
  double _maxListeners = 100;
  int _guestSeatCount = 8;
  AudioBroadcastMode _audioMode = AudioBroadcastMode.speechMono;
  bool _unlimited = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _topic = _topics.first;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    Haptics.tap();
    final media = await pickAndUploadImage(context, purpose: 'room');
    if (media == null || !mounted) return;
    setState(() => _coverUrl = media.url);
  }

  Future<void> _start() async {
    FocusScope.of(context).unfocus();
    final validation = validateRoomTitle(_title.text);
    if (validation != null) {
      showSnack(context, validation, isError: true);
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final room = await context.api.createRoom(
        title: _title.text.trim(),
        topic: _topic,
        coverUrl: _coverUrl,
        maxListeners: _unlimited ? 5000 : _maxListeners.round(),
        guestSeatCount: _guestSeatCount,
        audioMode: _audioMode.wireValue,
      );
      if (!mounted) return;
      Haptics.heavy();
      Navigator.of(context).pushReplacementNamed(
        Routes.liveRoom,
        arguments: LiveRoomArgs(roomId: room.id, isHost: true),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        final verified = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          backgroundColor: DnkColors.surface,
          builder: (_) => Decree147PhoneOtpSheet(
            onRequestOtp: (phone, birthYear, guardianPhone) async {
              final res = await context.api.requestVietnamPhoneOtp(
                phone: phone,
                birthYear: birthYear,
                guardianPhone: guardianPhone,
              );
              return '${res['challengeId'] ?? ''}';
            },
            onVerifyOtp: (cid, otp) =>
                context.api.verifyVietnamPhoneOtp(challengeId: cid, code: otp),
          ),
        );
        if (verified == true && mounted) {
          setState(() => _submitting = false);
          await _start();
          return;
        }
      }
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        'Không tạo được phòng Live. Vui lòng thử lại.',
        isError: true,
      );
      debugPrint('create room failed: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Tạo phòng Live')),
      body: NightBackdrop(
        intensity: 0.5,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            DnkSpacing.lg,
            DnkSpacing.sm,
            DnkSpacing.lg,
            34,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _coverPicker(),
              const SizedBox(height: 20),
              const FieldLabel('Tên phòng', required: true),
              DnkTextField(
                controller: _title,
                hint: 'VD: Đêm nhạc Hằng Nga dưới ánh trăng',
                icon: Icons.podcasts_rounded,
                maxLength: 60,
                textInputAction: TextInputAction.done,
              ),
              const SizedBox(height: 8),
              const FieldLabel('Chủ đề', required: true),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final topic in _topics)
                    FilterPill(
                      label: topic,
                      selected: _topic == topic,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _topic = topic);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 20),
              const FieldLabel('Số ghế khách mời giao lưu (1 DJ + 4..8 ghế)'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final count in const [4, 6, 8])
                    FilterPill(
                      label: '$count ghế khách',
                      selected: _guestSeatCount == count,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _guestSeatCount = count);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const FieldLabel('Chế độ âm thanh Opus kép'),
              SegmentedButton<AudioBroadcastMode>(
                segments: const [
                  ButtonSegment<AudioBroadcastMode>(
                    value: AudioBroadcastMode.speechMono,
                    label: Text('Thoại Mono 48k'),
                    icon: Icon(Icons.record_voice_over_rounded, size: 16),
                  ),
                  ButtonSegment<AudioBroadcastMode>(
                    value: AudioBroadcastMode.djMusicStereo,
                    label: Text('Nhạc/Hát Stereo 128k'),
                    icon: Icon(Icons.music_note_rounded, size: 16),
                  ),
                ],
                selected: <AudioBroadcastMode>{_audioMode},
                onSelectionChanged: (s) {
                  Haptics.tap();
                  setState(() => _audioMode = s.first);
                },
              ),
              const SizedBox(height: 22),
              FieldLabel(
                'Số người nghe tối đa',
                trailing: Switch(
                  value: _unlimited,
                  onChanged: (v) {
                    Haptics.tap();
                    setState(() => _unlimited = v);
                  },
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _unlimited
                              ? Icons.all_inclusive_rounded
                              : Icons.groups_2_outlined,
                          size: 18,
                          color: DnkColors.gold,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _unlimited
                              ? 'Không giới hạn người nghe'
                              : '${_maxListeners.round()} người',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (!_unlimited)
                      Slider(
                        value: _maxListeners,
                        min: 20,
                        max: 500,
                        divisions: 24,
                        label: '${_maxListeners.round()}',
                        onChanged: (v) => setState(() => _maxListeners = v),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(top: 8, bottom: 6),
                        child: Text(
                          'Phòng sẽ nhận tối đa theo cấu hình máy chủ.',
                          style: TextStyle(
                            fontSize: 11,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(DnkSpacing.md),
                decoration: BoxDecoration(
                  color: DnkColors.surface2.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _GuideRow(
                      icon: Icons.bolt_rounded,
                      text: 'Phòng Live trước đó của bạn (nếu có) sẽ tự động kết thúc khi phòng mới bắt đầu.',
                    ),
                    SizedBox(height: 8),
                    _GuideRow(
                      icon: Icons.gavel_rounded,
                      text: 'Nghiêm cấm nội dung vi phạm pháp luật, bạo lực, đồi trụy hoặc xúc phạm người khác.',
                    ),
                    SizedBox(height: 8),
                    _GuideRow(
                      icon: Icons.headset_mic_rounded,
                      text: 'Hãy kiểm tra micro và tai nghe trước khi bắt đầu phát sóng.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              PrimaryButton(
                label: 'Bắt đầu phát sóng',
                icon: Icons.sensors_rounded,
                loading: _submitting,
                height: 54,
                onPressed: _start,
              ),
              const SizedBox(height: 12),
              const Text(
                'Bằng việc phát sóng, bạn xác nhận tuân thủ Quy tắc cộng đồng và '
                'Tuyên bố miễn trừ trách nhiệm của DNK Radio.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverPicker() {
    final radius = BorderRadius.circular(DnkRadius.lg);
    return GestureDetector(
      onTap: _pickCover,
      child: Container(
        height: 176,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.3)),
          color: DnkColors.surface2,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_coverUrl != null)
              RemoteImage(url: _coverUrl, radius: BorderRadius.zero)
            else
              DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x2ED4A24C), DnkColors.surface2],
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    ArchLogo(size: 52, glow: false, lightIntensity: 0.85),
                    SizedBox(height: 12),
                    Text(
                      'Thêm ảnh bìa cho phòng Live',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Chạm để chọn từ thư viện ảnh',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0x6608060A)],
                    stops: [0.6, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Row(
                children: [
                  if (_coverUrl != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _CoverAction(
                        icon: Icons.close_rounded,
                        onTap: () => setState(() => _coverUrl = null),
                      ),
                    ),
                  _CoverAction(
                    icon: Icons.photo_library_outlined,
                    label: _coverUrl == null ? 'Chọn ảnh' : 'Đổi ảnh',
                    onTap: _pickCover,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverAction extends StatelessWidget {
  const _CoverAction({required this.icon, required this.onTap, this.label});

  final IconData icon;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(DnkRadius.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: DnkColors.textPrimary),
              if (label != null) ...[
                const SizedBox(width: 5),
                Text(
                  label!,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: DnkColors.gold.withValues(alpha: 0.8)),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              height: 1.55,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}
