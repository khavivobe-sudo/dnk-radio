import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../common/dnk_ui.dart';

/// Moderation report form: reason, description, optional screenshot.
class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.args});

  final ReportArgs args;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  static const List<({String value, String label})> _reasons = [
    (value: 'spam', label: 'Spam / Quảng cáo rác'),
    (value: 'abuse', label: 'Xúc phạm / Quấy rối'),
    (value: 'nudity', label: 'Nội dung đồi trụy'),
    (value: 'violence', label: 'Bạo lực / Đe doạ'),
    (value: 'scam', label: 'Lừa đảo / Chiếm đoạt'),
    (value: 'copyright', label: 'Vi phạm bản quyền'),
    (value: 'other', label: 'Lý do khác'),
  ];

  final TextEditingController _description = TextEditingController();
  String? _reason;
  String? _screenshotUrl;
  bool _submitting = false;
  bool _uploading = false;
  bool _submitted = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  String get _targetLabel {
    switch (widget.args.targetType) {
      case 'user':
        return 'Người dùng';
      case 'room':
        return 'Phòng Live';
      case 'post':
        return 'Bài viết';
      case 'comment':
        return 'Bình luận';
      default:
        return 'Nội dung';
    }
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
    if (_reason == null) {
      showSnack(context, 'Vui lòng chọn lý do báo cáo.', isError: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await context.api.createReport(
        targetType: widget.args.targetType,
        targetId: widget.args.targetId,
        reason: _reason!,
        description: _description.text.trim().isEmpty
            ? null
            : _description.text.trim(),
        screenshotUrl: _screenshotUrl,
      );
      if (!mounted) return;
      Haptics.impact();
      SuccessBurst.show(context, message: 'Cảm ơn bạn đã báo cáo');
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
        'Không gửi được báo cáo. Vui lòng thử lại.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Báo cáo nội dung')),
      body: _submitted ? _success() : _form(),
    );
  }

  Widget _success() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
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
                  Icons.shield_rounded,
                  size: 40,
                  color: DnkColors.textOnGold,
                ),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Cảm ơn bạn đã báo cáo',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ban quản trị DNK Radio đã nhận được báo cáo và sẽ xem xét trong thời gian sớm nhất. '
              'Chúng tôi giữ kín danh tính người báo cáo.',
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
    );
  }

  Widget _form() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.sm,
        DnkSpacing.lg,
        30,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(DnkSpacing.md),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: DnkColors.gold.withValues(alpha: 0.1),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Icon(
                    Icons.flag_outlined,
                    size: 18,
                    color: DnkColors.gold,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Báo cáo $_targetLabel',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.args.targetLabel.isEmpty
                            ? 'Mã nội dung: ${widget.args.targetId}'
                            : widget.args.targetLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const FieldLabel('Lý do báo cáo', required: true),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _reason,
                isExpanded: true,
                dropdownColor: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                icon: const Icon(
                  Icons.expand_more_rounded,
                  color: DnkColors.textTertiary,
                ),
                hint: const Text(
                  'Chọn lý do phù hợp nhất…',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13.5,
                  color: DnkColors.textPrimary,
                ),
                items: [
                  for (final reason in _reasons)
                    DropdownMenuItem<String>(
                      value: reason.value,
                      child: Text(reason.label),
                    ),
                ],
                onChanged: (v) {
                  Haptics.tap();
                  setState(() => _reason = v);
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Mô tả chi tiết'),
          TextField(
            controller: _description,
            maxLines: 4,
            minLines: 3,
            maxLength: 500,
            style: const TextStyle(fontSize: 13.5, height: 1.5),
            cursorColor: DnkColors.gold,
            decoration: const InputDecoration(
              hintText: 'Mô tả ngắn gọn điều bạn chứng kiến để Ban quản trị xử lý nhanh hơn…',
              counterStyle: TextStyle(
                fontSize: 10.5,
                color: DnkColors.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          const FieldLabel('Ảnh chụp màn hình (không bắt buộc)'),
          GestureDetector(
            onTap: _uploading ? null : _pickScreenshot,
            child: Container(
              height: _screenshotUrl == null ? 104 : 168,
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(
                  color: DnkColors.border,
                  style: BorderStyle.solid,
                ),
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
                                size: 26,
                                color: DnkColors.gold,
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Thêm ảnh chụp màn hình',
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
                            onTap: () => setState(() => _screenshotUrl = null),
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
          Container(
            padding: const EdgeInsets.all(DnkSpacing.md),
            decoration: BoxDecoration(
              color: DnkColors.surface2.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(
                  Icons.privacy_tip_outlined,
                  size: 15,
                  color: DnkColors.gold,
                ),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Báo cáo sai sự thật có thể bị xử lý theo quy định. '
                    'Thông tin người báo cáo được bảo mật tuyệt đối.',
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
            label: 'Gửi báo cáo',
            icon: Icons.send_rounded,
            loading: _submitting,
            onPressed: _submit,
          ),
          const SizedBox(height: 12),
          const Center(child: OrnamentDivider(width: 100, opacity: 0.4)),
        ],
      ),
    );
  }
}
