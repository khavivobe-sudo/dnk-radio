import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/audio/ambient_sound.dart';
import '../../core/router/routes.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/auth_state.dart';
import '../../services/audio/mic_profile.dart' show LatencyMode;
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../common/dnk_ui.dart';
import '../legal/disclaimer_page.dart';
import '../live/live_room_controller.dart';
import 'appearance_page.dart';
import 'blocked_users_page.dart';
import 'feedback_page.dart';

/// App preferences, privacy, admin-only tools and app information.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final auth = context.watch<AuthState>();
    final dayState = DayPhaseScope.stateOf(context);
    final palette = dayState.palette;
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(title: const Text('Cài đặt')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.sm,
          DnkSpacing.lg,
          30,
        ),
        children: [
          _appCard(palette),
          const SizedBox(height: 6),
          _section(
            title: 'm thanh',
            children: [
              _switchRow(
                icon: Icons.volume_up_outlined,
                title: 'm thanh ứng dụng',
                subtitle: 'Nhạc nền không gian rất nhẹ, chuông chuyển cổng và âm phòng Live',
                value: settings.soundEnabled,
                onChanged: (v) {
                  Haptics.tap();
                  settings.setSound(v);
                },
              ),
              _navRow(
                context,
                icon: Icons.graphic_eq_rounded,
                title: 'Nghe thử không gian',
                subtitle: 'Tiếng chuông nhẹ và nhạc nền của ngôi nhà',
                onTap: () {
                  AmbientSound.instance.wake();
                  AmbientSound.instance.playChime();
                  showSnack(
                    context,
                    settings.soundEnabled
                        ? 'm thanh không gian đang phát rất nhẹ.'
                        : 'm thanh đang tắt — bật "m thanh ứng dụng" để nghe.',
                  );
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(14, 6, 14, 2),
                child: Text(
                  'Chất lượng truyền dẫn',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              _qualityRow(
                context,
                settings,
                value: 'low',
                title: 'Tiết kiệm dữ liệu',
                subtitle: 'Độ trễ thấp nhất, phù hợp mạng yếu',
              ),
              _qualityRow(
                context,
                settings,
                value: 'balanced',
                title: 'Cân bằng',
                subtitle: 'Hài hoà giữa độ trễ và độ ổn định',
              ),
              _qualityRow(
                context,
                settings,
                value: 'high',
                title: 'Cao cấp',
                subtitle: 'Chất lượng âm thanh tốt nhất',
              ),
              // v3.4.0 — the latency control the user actually asked for: "mic ổn
              // không delay". This is separate from the data-saving preset above
              // because it drives the live-mic pipeline (jitter buffer + Opus
              // packetisation), not the ambient audio bitrate.
              const Padding(
                padding: EdgeInsets.fromLTRB(14, 14, 14, 2),
                child: Text(
                  'Độ trễ micro khi Live',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              for (final mode in LatencyMode.values)
                _latencyRow(context, settings, mode),
            ],
          ),
          _section(
            title: 'Giao diện',
            children: [
              _navRow(
                context,
                icon: Icons.palette_outlined,
                title: 'Tuỳ biến giao diện',
                subtitle: 'Bảng màu nhấn, bong bóng chat, cỡ chữ, hiệu ứng',
                onTap: () {
                  Haptics.tap();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AppearancePage(),
                    ),
                  );
                },
              ),
            ],
          ),
          _section(
            title: 'Trải nghiệm',
            children: [
              _switchRow(
                icon: Icons.vibration_rounded,
                title: 'Phản hồi rung',
                subtitle: 'Rung nhẹ khi thao tác và tặng quà',
                value: settings.hapticsEnabled,
                onChanged: (v) {
                  Haptics.tap();
                  settings.setHaptics(v);
                },
              ),
              _switchRow(
                icon: Icons.notifications_active_outlined,
                title: 'Thông báo',
                subtitle: 'Người theo dõi phát sóng, quà tặng và báo cáo',
                value: settings.notificationsEnabled,
                onChanged: (v) {
                  Haptics.tap();
                  settings.setNotifications(v);
                },
              ),
            ],
          ),
          _dayPhaseSection(context, dayState, palette),
          _section(
            title: 'Quyền riêng tư',
            children: [
              _navRow(
                context,
                icon: Icons.person_off_outlined,
                title: 'Người dùng bị chặn',
                subtitle: 'Quản lý danh sách chặn của bạn',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BlockedUsersPage(),
                  ),
                ),
              ),
              if (auth.isLoggedIn)
                _navRow(
                  context,
                  icon: Icons.key_rounded,
                  title: 'Đổi mật khẩu tài khoản',
                  subtitle: 'Cập nhật mật khẩu đăng nhập của bạn',
                  onTap: () => _openChangePassword(context),
                ),
            ],
          ),
          _section(
            title: 'Ứng dụng',
            children: [
              _navRow(
                context,
                icon: Icons.workspace_premium_rounded,
                title: 'DNK VIP',
                subtitle: 'Cấp bậc, ưu đãi giảm giá và bảng xếp hạng',
                onTap: () => AppNav.push(Routes.vip),
              ),
              _navRow(
                context,
                icon: Icons.network_check_rounded,
                title: 'Chẩn đoán realtime',
                subtitle: 'Độ trễ socket, jitter và lệch đồng hồ',
                onTap: () => AppNav.push(Routes.realtimeDiagnostics),
              ),
              _navRow(
                context,
                icon: Icons.gavel_rounded,
                title: 'Tuyên bố miễn trừ trách nhiệm',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DisclaimerPage(),
                  ),
                ),
              ),
              _navRow(
                context,
                icon: Icons.mark_email_read_outlined,
                title: 'Góp ý & phản hồi',
                subtitle: 'Giúp DNK Radio tốt hơn mỗi ngày',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const FeedbackPage()),
                ),
              ),
              _navRow(
                context,
                icon: Icons.info_outline_rounded,
                title: 'Phiên bản ứng dụng',
                trailing: Text(
                  appVersionLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            label: 'Đăng xuất',
            icon: Icons.logout_rounded,
            danger: true,
            onPressed: () => _logout(context, auth),
          ),
          const SizedBox(height: 20),
          const Center(child: OrnamentDivider(width: 110)),
          const SizedBox(height: 12),
          const Text(
            'DNK RADIO · NGÔI NHÀ ÂM NHẠC',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.2,
              color: DnkColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _appCard(DayPalette palette) {
    return Container(
      padding: const EdgeInsets.all(DnkSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.haze.withValues(alpha: 0.13),
            const Color(0x08000000),
          ],
        ),
        border: Border.all(color: palette.accent.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          const BreathingArchMark(size: 42),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DNK Radio',
                style: TextStyle(
                  fontFamily: 'Playfair',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.4,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'm thanh trực tiếp · Kết nối thật',
                style: TextStyle(fontSize: 11, color: DnkColors.textTertiary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required List<Widget> children,
    bool accent = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Row(
              children: [
                Text(
                  title.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                    color: accent ? DnkColors.gold : DnkColors.textTertiary,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 760),
                    curve: Curves.easeOutCubic,
                    builder: (_, t, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: t,
                      child: const GoldHairline(opacity: 0.16),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
      child: Row(
        children: [
          Icon(icon, size: 19, color: DnkColors.gold),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    );
  }

  Widget _qualityRow(
    BuildContext context,
    AppSettings settings, {
    required String value,
    required String title,
    required String subtitle,
  }) {
    final selected = settings.audioQuality == value;
    return InkWell(
      onTap: () {
        Haptics.tap();
        settings.setAudioQuality(value);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: selected
                  ? const Icon(
                      Icons.radio_button_checked_rounded,
                      size: 19,
                      color: DnkColors.gold,
                    )
                  : const Icon(
                      Icons.radio_button_unchecked_rounded,
                      size: 19,
                      color: DnkColors.textTertiary,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? DnkColors.goldBright
                          : DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (value == 'high')
              const Text(
                'KHUYÊN DÙNG',
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: DnkColors.gold,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One option of the live-mic latency selector.
  ///
  /// Unlike [_qualityRow] this writes through `setLatencyMode`, which not only
  /// persists the choice but also re-tunes any room currently open (the engine
  /// exposes `applyLatencyMode`, and `LiveRoomController` forwards it). Changing
  /// latency mid-session is the whole point: the user notices the delay while
  /// talking, not while browsing settings.
  Widget _latencyRow(
    BuildContext context,
    AppSettings settings,
    LatencyMode mode,
  ) {
    final selected = settings.latencyMode == mode;
    return InkWell(
      onTap: () {
        Haptics.tap();
        settings.setLatencyMode(mode);
        // If a live room is open right now, re-tune its engine immediately. The
        // user picks this because they can *hear* the delay; making them leave
        // and re-enter the room to apply it would be the wrong experience.
        final room = LiveRoomController.current;
        if (room != null) {
          unawaited(room.applyLatencyMode(mode));
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: selected
                  ? const Icon(
                      Icons.radio_button_checked_rounded,
                      size: 19,
                      color: DnkColors.gold,
                    )
                  : const Icon(
                      Icons.radio_button_unchecked_rounded,
                      size: 19,
                      color: DnkColors.textTertiary,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.label,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? DnkColors.goldBright : DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    mode.description,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (mode == LatencyMode.balanced)
              const Text(
                'KHUYÊN DÙNG',
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: DnkColors.gold,
                ),
              ),
            if (mode == LatencyMode.ultra)
              Text(
                '${mode.jitterTargetMs}ms',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textTertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              Haptics.tap();
              onTap();
            },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: DnkColors.gold),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : const Icon(
                        Icons.chevron_right_rounded,
                        size: 19,
                        color: DnkColors.textTertiary,
                      )),
          ],
        ),
      ),
    );
  }

  /// The house's light, with a manual preview override for QA and the client.
  Widget _dayPhaseSection(
    BuildContext context,
    DayPhaseState dayState,
    DayPalette palette,
  ) {
    final clock = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(dayState.now),
      alwaysUse24HourFormat: true,
    );
    return _section(
      title: 'Ánh sáng theo thời khắc',
      accent: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          palette.haze.withValues(alpha: 0.55),
                          palette.haze.withValues(alpha: 0.04),
                        ],
                      ),
                      border: Border.all(
                        color: palette.accent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Icon(
                      dayState.phase.isDaylight
                          ? Icons.wb_sunny_outlined
                          : Icons.nightlight_round,
                      size: 19,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${dayState.phase.label} · ${dayState.phase.window}',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.goldBright,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dayState.phase.poetry,
                          style: const TextStyle(
                            fontSize: 10.5,
                            height: 1.4,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        clock,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Text(
                        'giờ thật',
                        style: TextStyle(
                          fontSize: 8.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                dayState.isOverridden
                    ? 'Đang xem trước thủ công. Chọn “Theo đồng hồ” để trở về ánh sáng thật.'
                    : 'Cả ngôi nhà đổi màu theo đồng hồ thật: hoàng hôn ấm, nửa đêm tím than, rạng sáng ánh bạc, bình minh hồng và ban ngày xanh tĩnh.',
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.5,
                  color: DnkColors.textTertiary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _phaseChip(
                    'Theo đồng hồ',
                    dayState.override == null,
                    onTap: () {
                      Haptics.tap();
                      dayState.setOverride(null);
                    },
                  ),
                  for (final phase in DayPhase.values)
                    _phaseChip(
                      phase.label,
                      dayState.override == phase,
                      onTap: () {
                        Haptics.tap();
                        AmbientSound.instance.playChime();
                        dayState.setOverride(phase);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _phaseChip(
    String label,
    bool selected, {
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? DnkColors.goldDeep : DnkColors.surface3,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.18),
                    blurRadius: 10,
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
          ),
        ),
      ),
    );
  }

  Future<void> _openChangePassword(BuildContext context) async {
    await DnkBottomSheet.show<void>(
      context,
      child: const _ChangePasswordSheet(),
    );
  }

  Future<void> _logout(BuildContext context, AuthState auth) async {
    final ok = await confirmDialog(
      context,
      title: 'Đăng xuất?',
      message: 'Bạn sẽ cần đăng nhập lại để tiếp tục sử dụng DNK Radio.',
      confirmLabel: 'Đăng xuất',
      destructive: true,
    );
    if (!ok) return;
    await auth.logout();
    AppNav.root(Routes.login);
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  bool _saving = false;
  bool _obscure = true;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final current = _current.text;
    final next = _next.text;
    if (current.isEmpty || next.isEmpty) {
      showSnack(
        context,
        'Vui lòng nhập đầy đủ mật khẩu hiện tại và mật khẩu mới.',
        isError: true,
      );
      return;
    }
    if (next.length < 8) {
      showSnack(
        context,
        'Mật khẩu mới phải có ít nhất 8 ký tự.',
        isError: true,
      );
      return;
    }
    if (next != _confirm.text) {
      showSnack(context, 'Mật khẩu xác nhận không khớp.', isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<AuthState>().changeOwnPassword(
        current: current,
        next: next,
      );
      if (!mounted) return;
      SuccessBurst.show(context, message: 'Đã đổi mật khẩu');
      Navigator.of(context).pop();
      showSnack(context, 'Đã đổi mật khẩu');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.sm,
        DnkSpacing.lg,
        DnkSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.key_rounded, size: 19, color: DnkColors.gold),
              const SizedBox(width: 9),
              const Text(
                'Đổi mật khẩu tài khoản',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DnkTextField(
            controller: _current,
            label: 'Mật khẩu hiện tại',
            obscure: _obscure,
            icon: Icons.lock_outline_rounded,
          ),
          const SizedBox(height: 12),
          DnkTextField(
            controller: _next,
            label: 'Mật khẩu mới',
            obscure: _obscure,
            icon: Icons.lock_reset_rounded,
            suffix: IconButton(
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
            ),
          ),
          const SizedBox(height: 12),
          DnkTextField(
            controller: _confirm,
            label: 'Xác nhận mật khẩu mới',
            obscure: _obscure,
            icon: Icons.verified_outlined,
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: 'Cập nhật mật khẩu',
            loading: _saving,
            onPressed: _submit,
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
