import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';

/// Full legal disclaimer, rendered as numbered archival cards.
/// When [fromLogin] is true a “Đã đọc & đồng ý” action is pinned at the bottom.
class DisclaimerPage extends StatelessWidget {
  const DisclaimerPage({super.key, this.fromLogin = false});

  final bool fromLogin;

  @override
  Widget build(BuildContext context) {
    final sections = AppConfig.legalDisclaimerSections;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Tuyên bố miễn trừ trách nhiệm')),
      body: NightBackdrop(
        intensity: 0.55,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DnkSpacing.lg,
                  DnkSpacing.sm,
                  DnkSpacing.lg,
                  28,
                ),
                children: [
                  const SizedBox(height: 8),
                  Center(
                    child: ArchedPanel(
                      archRadius: 78,
                      bottomRadius: 14,
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.45),
                      ),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x22D4A24C), Color(0x05000000)],
                      ),
                      child: const SizedBox(
                        width: 156,
                        height: 176,
                        child: Center(
                          child: ArchLogo(
                            size: 62,
                            glow: false,
                            lightIntensity: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    AppConfig.legalDisclaimerTitle,
                    textAlign: TextAlign.center,
                    style: AppTheme.marcellus(17, color: DnkColors.goldBright),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'DNK RADIO · “Ngôi nhà âm nhạc”',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      letterSpacing: 2.4,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Center(child: OrnamentDivider(width: 150)),
                  const SizedBox(height: 20),
                  for (var i = 0; i < sections.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _LegalSection(index: i, raw: sections[i]),
                    ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(DnkSpacing.md),
                    decoration: BoxDecoration(
                      color: DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(color: DnkColors.borderSoft),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: DnkColors.gold,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Nếu bạn không đồng ý với bất kỳ nội dung nào trong tuyên bố này, '
                            'vui lòng ngừng sử dụng ứng dụng. Việc tiếp tục sử dụng đồng nghĩa '
                            'bạn chấp nhận toàn bộ các điều khoản trên.',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11.5,
                              height: 1.6,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Phiên bản 1.0 · $appVersionLabel',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (fromLogin)
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(
                    DnkSpacing.lg,
                    DnkSpacing.md,
                    DnkSpacing.lg,
                    DnkSpacing.md,
                  ),
                  decoration: const BoxDecoration(
                    color: DnkColors.ink2,
                    border: Border(
                      top: BorderSide(color: DnkColors.borderSoft),
                    ),
                  ),
                  child: PrimaryButton(
                    label: 'Đã đọc & đồng ý',
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: () {
                      Haptics.impact();
                      Navigator.of(context).pop(true);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LegalSection extends StatelessWidget {
  const _LegalSection({required this.index, required this.raw});

  final int index;
  final String raw;

  static final RegExp _numberPrefix = RegExp(r'^(\d+)\.\s*');

  @override
  Widget build(BuildContext context) {
    final match = _numberPrefix.firstMatch(raw);
    final body = match == null ? raw : raw.substring(match.end);
    final number = match?.group(1) ?? '${index + 1}';
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.md,
        DnkSpacing.md,
        DnkSpacing.md,
        DnkSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  DnkColors.gold.withValues(alpha: 0.22),
                  DnkColors.goldDeep.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
            ),
            child: Text(
              number.padLeft(2, '0'),
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: DnkColors.goldBright,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  body.split(':').first.trim().isEmpty
                      ? 'Điều $number'
                      : _headingOf(body),
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _paragraphOf(body),
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.8,
                    height: 1.65,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// “1. Trách nhiệm Nội dung Người dùng (UGC): …” → heading before the colon.
  String _headingOf(String body) {
    final idx = body.indexOf(':');
    if (idx <= 0 || idx > body.length - 2) return 'Điều';
    return body.substring(0, idx).trim();
  }

  String _paragraphOf(String body) {
    final idx = body.indexOf(':');
    if (idx <= 0) return body.trim();
    return body.substring(idx + 1).trim();
  }
}
