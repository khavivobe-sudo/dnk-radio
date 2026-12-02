import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../common/dnk_ui.dart';

/// Feedback / feature request form with optional screenshot.
class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _content = TextEditingController();
  final TextEditingController _contact = TextEditingController();
  String? _screenshotUrl;
  bool _submitting = false;
  bool _uploading = false;
  bool _submitted = false;

  @override
  void dispose() {
    _subject.dispose();
    _content.dispose();
    _contact.dispose();
    super.dispose();
  }

  Future<void> _pickScreenshot() async {
    if (_uploading) return;
    Haptics.tap();
    setState(() => _uploading = true);
    try {
      final media = await pickAndUploadImage(context, purpose: 'report');
      if (media == null || !mounted) return;
      setState(() => _screenshotUrl = media.url);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final subject = _subject.text.trim();
    final content = _content.text.trim();
    if (subject.isEmpty || content.isEmpty) {
      showSnack(
        context,
        'Vui lòng nhập tiêu đề và nội dung góp ý.',
        isError: true,
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await context.api.sendFeedback(
        subject: subject,
        content: content,
        contact: _contact.text.trim().isEmpty ? null : _contact.text.trim(),
        screenshotUrl: _screenshotUrl,
      );
      if (!mounted) return;
      Haptics.impact();
      SuccessBurst.show(context, message: 'Cảm ơn bạn đã góp ý');
      setState(() {
        _submitting = false;
        _submitted = true;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnack(
        context,
        'Không gửi được góp ý. Vui lòng thử lại.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthState>().user;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Góp ý & phản hồi')),
      body: _submitted
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.5, end: 1),
                      duration: const Duration(milliseconds: 480),
                      curve: Curves.elasticOut,
                      builder: (_, value, child) =>
                          Transform.scale(scale: value, child: child),
                      child: Container(
                        width: 82,
                        height: 82,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: DnkColors.goldGradient,
                          boxShadow: [
                            BoxShadow(
                              color: DnkColors.gold.withValues(alpha: 0.32),
                              blurRadius: 28,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.mark_email_read_rounded,
                          size: 38,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Đã gửi góp ý',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Cảm ơn bạn đã dành thời gian chia sẻ. '
                      'Đội ngũ DNK Radio luôn đọc từng phản hồi để hoàn thiện “ngôi nhà âm nhạc”.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: 220,
                      child: PrimaryButton(
                        label: 'Hoàn tất',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                DnkSpacing.lg,
                DnkSpacing.sm,
                DnkSpacing.lg,
                30,
              ),
              children: [
                Container(
                  padding: const EdgeInsets.all(DnkSpacing.lg),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(DnkRadius.lg),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0x1FD4A24C), Color(0x08000000)],
                    ),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.favorite_border_rounded,
                        size: 22,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Chào ${user?.displayName ?? 'bạn'}, hãy cho chúng tôi biết điều bạn muốn '
                          'thay đổi ở DNK Radio.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const FieldLabel('Tiêu đề', required: true),
                TextField(
                  controller: _subject,
                  maxLength: 120,
                  style: const TextStyle(fontSize: 14),
                  cursorColor: DnkColors.gold,
                  decoration: const InputDecoration(
                    hintText: 'VD: Thêm chế độ hẹn giờ tắt nhạc',
                    counterStyle: TextStyle(
                      fontSize: 10.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const FieldLabel('Nội dung góp ý', required: true),
                TextField(
                  controller: _content,
                  maxLines: 6,
                  minLines: 4,
                  maxLength: 1000,
                  style: const TextStyle(fontSize: 13.5, height: 1.5),
                  cursorColor: DnkColors.gold,
                  decoration: const InputDecoration(
                    hintText:
                        'Mô tả chi tiết điều bạn góp ý hoặc lỗi bạn gặp phải…',
                    counterStyle: TextStyle(
                      fontSize: 10.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const FieldLabel('Thông tin liên hệ'),
                TextField(
                  controller: _contact,
                  style: const TextStyle(fontSize: 14),
                  cursorColor: DnkColors.gold,
                  decoration: const InputDecoration(
                    hintText: 'Email hoặc số điện thoại (không bắt buộc)',
                    prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 16),
                const FieldLabel('Ảnh đính kèm (không bắt buộc)'),
                GestureDetector(
                  onTap: _uploading ? null : _pickScreenshot,
                  child: Container(
                    height: _screenshotUrl == null ? 96 : 168,
                    decoration: BoxDecoration(
                      color: DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(color: DnkColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _screenshotUrl == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: _uploading
                                ? const [
                                    SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: DnkColors.gold,
                                      ),
                                    ),
                                  ]
                                : const [
                                    Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 24,
                                      color: DnkColors.gold,
                                    ),
                                    SizedBox(height: 5),
                                    Text(
                                      'Đính kèm ảnh minh hoạ',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: DnkColors.textTertiary,
                                      ),
                                    ),
                                  ],
                          )
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              RemoteImage(url: _screenshotUrl),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _screenshotUrl = null),
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 15,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 22),
                PrimaryButton(
                  label: 'Gửi góp ý',
                  icon: Icons.send_rounded,
                  loading: _submitting,
                  onPressed: _submit,
                ),
                const SizedBox(height: 10),
                const Center(child: OrnamentDivider(width: 100, opacity: 0.4)),
              ],
            ),
    );
  }
}
