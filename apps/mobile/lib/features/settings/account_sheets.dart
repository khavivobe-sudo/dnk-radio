import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import 'account_api.dart';

// ============================================================================
// 1. Two-Factor Authentication (2FA) management sheet
// ============================================================================

/// Bottom sheet for enabling or disabling email-OTP two-factor authentication.
class TwoFactorSettingsSheet extends StatefulWidget {
  const TwoFactorSettingsSheet({super.key, this.initialStatus});

  final TwoFactorStatus? initialStatus;

  @override
  State<TwoFactorSettingsSheet> createState() => _TwoFactorSettingsSheetState();
}

class _TwoFactorSettingsSheetState extends State<TwoFactorSettingsSheet> {
  final TextEditingController _otp = TextEditingController();
  final TextEditingController _password = TextEditingController();

  TwoFactorStatus? _status;
  TwoFactorOtpRequest? _pendingOtp;
  List<String>? _recoveryCodes;
  bool _loading = true;
  bool _busy = false;
  bool _obscurePassword = true;
  int _remainingSec = 0;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _loading = _status == null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _otp.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final fresh = await context.api.twoFactorStatus();
      if (!mounted) return;
      setState(() {
        _status = fresh;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _startCountdown(int seconds) {
    _countdown?.cancel();
    _remainingSec = seconds.clamp(0, 3600);
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_remainingSec <= 1) {
        timer.cancel();
        setState(() => _remainingSec = 0);
      } else {
        setState(() => _remainingSec--);
      }
    });
  }

  Future<void> _requestOtp({required String purpose}) async {
    if (_busy) return;
    Haptics.tap();
    setState(() => _busy = true);
    try {
      final res = await context.api.requestTwoFactorOtp(purpose: purpose);
      if (!mounted) return;
      _otp.clear();
      _startCountdown(res.expiresInSec);
      setState(() {
        _pendingOtp = res;
        _busy = false;
      });
      showSnack(context, 'Đã gửi mã OTP tới ${res.maskedEmail}');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Không gửi được mã OTP. Vui lòng thử lại.', isError: true);
    }
  }

  Future<void> _confirmEnable() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showSnack(context, 'Vui lòng nhập đủ 6 chữ số của mã OTP.', isError: true);
      return;
    }
    Haptics.impact();
    setState(() => _busy = true);
    try {
      final result = await context.api.confirmTwoFactor(code: code);
      if (!mounted) return;
      _countdown?.cancel();
      setState(() {
        _busy = false;
        _pendingOtp = null;
        _recoveryCodes = result.recoveryCodes;
        _status = TwoFactorStatus(
          enabled: result.twoFactorEnabled,
          enabledAt: DateTime.now(),
          recoveryCodesRemaining: result.recoveryCodes.length,
        );
      });
      SuccessBurst.show(context, message: 'Đã bật bảo mật 2 lớp');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Không xác nhận được mã OTP.', isError: true);
    }
  }

  Future<void> _confirmDisable() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showSnack(context, 'Vui lòng nhập đủ 6 chữ số của mã OTP.', isError: true);
      return;
    }
    Haptics.impact();
    setState(() => _busy = true);
    try {
      await context.api.disableTwoFactor(
        code: code,
        password: _password.text.isEmpty ? null : _password.text,
      );
      if (!mounted) return;
      _countdown?.cancel();
      _password.clear();
      _otp.clear();
      setState(() {
        _busy = false;
        _pendingOtp = null;
        _status = const TwoFactorStatus(enabled: false);
      });
      showSnack(context, 'Đã tắt bảo mật 2 lớp (2FA).');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Không tắt được 2FA. Vui lòng thử lại.', isError: true);
    }
  }

  Future<void> _copyRecoveryCodes() async {
    final codes = _recoveryCodes;
    if (codes == null || codes.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: codes.join('\n')));
    if (!mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép ${codes.length} mã khôi phục 2FA');
  }

  static String _fmtClock(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _status?.enabled == true;
    final user = context.read<AuthState>().user;
    final likelyHasPassword = user?.provider != 'google';

    return SingleChildScrollView(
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
          _SheetHeader(
            icon: Icons.verified_user_outlined,
            title: 'Bảo mật 2 lớp (2FA)',
            onClose: () => Navigator.of(context).pop(_recoveryCodes != null),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: DnkColors.gold),
              ),
            )
          else if (_recoveryCodes != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: DnkColors.gold.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.42),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Lưu lại 10 mã khôi phục này ngay',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Mỗi mã chỉ dùng được 1 lần khi bạn không nhận được email OTP. Danh sách này sẽ không hiển thị lại.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final code in _recoveryCodes!)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: DnkColors.surface2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: DnkColors.borderSoft),
                          ),
                          child: Text(
                            code,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SecondaryButton(
              label: 'Sao chép toàn bộ mã khôi phục',
              icon: Icons.copy_rounded,
              onPressed: _copyRecoveryCodes,
            ),
            const SizedBox(height: 10),
            PrimaryButton(
              label: 'Tôi đã lưu, hoàn tất',
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(
                  color: enabled
                      ? DnkColors.jade.withValues(alpha: 0.45)
                      : DnkColors.borderSoft,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    enabled
                        ? Icons.shield_rounded
                        : Icons.shield_outlined,
                    color: enabled ? DnkColors.jade : DnkColors.textTertiary,
                    size: 22,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          enabled ? 'Đang bật 2FA qua email' : 'Chưa bật 2FA',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          enabled
                              ? 'Còn ${_status?.recoveryCodesRemaining ?? 0} mã khôi phục khả dụng.'
                              : 'Yêu cầu mã OTP 6 chữ số qua email mỗi khi đăng nhập bằng mật khẩu.',
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_pendingOtp == null)
              PrimaryButton(
                label: enabled ? 'Gửi mã OTP để tắt 2FA' : 'Gửi mã OTP kích hoạt 2FA',
                icon: Icons.mark_email_unread_outlined,
                loading: _busy,
                onPressed: () =>
                    _requestOtp(purpose: enabled ? 'disable' : 'enable'),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Mã đã gửi tới ${_pendingOtp!.maskedEmail}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    _remainingSec > 0 ? _fmtClock(_remainingSec) : 'Hết hạn',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _remainingSec > 0
                          ? DnkColors.goldBright
                          : DnkColors.danger,
                    ),
                  ),
                ],
              ),
              if (kDebugMode && (_pendingOtp!.devCode ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _otp.text = _pendingOtp!.devCode!,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: DnkColors.gold.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(DnkRadius.sm),
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      'Debug OTP: ${_pendingOtp!.devCode} (chạm để điền)',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              DnkTextField(
                controller: _otp,
                label: 'Mã OTP 6 chữ số',
                hint: '000000',
                icon: Icons.pin_outlined,
                keyboardType: TextInputType.number,
                maxLength: 6,
              ),
              if (enabled) ...[
                const SizedBox(height: 10),
                DnkTextField(
                  controller: _password,
                  label: likelyHasPassword
                      ? 'Mật khẩu tài khoản'
                      : 'Mật khẩu (nếu có)',
                  hint: 'Nhập mật khẩu hiện tại',
                  obscure: _obscurePassword,
                  icon: Icons.lock_outline_rounded,
                  suffix: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (enabled)
                SecondaryButton(
                  label: _busy ? 'Đang xử lý…' : 'Xác nhận tắt 2FA',
                  danger: true,
                  onPressed: _busy ? null : _confirmDisable,
                )
              else
                PrimaryButton(
                  label: 'Xác nhận bật 2FA',
                  loading: _busy,
                  onPressed: _confirmEnable,
                ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _requestOtp(purpose: enabled ? 'disable' : 'enable'),
                child: const Text('Gửi lại mã OTP'),
              ),
            ],
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. Active Sessions management sheet
// ============================================================================

/// Displays active login sessions (`GET /api/v1/auth/sessions`) and lets the
/// user revoke individual sessions or all other devices.
class ActiveSessionsSheet extends StatefulWidget {
  const ActiveSessionsSheet({super.key});

  @override
  State<ActiveSessionsSheet> createState() => _ActiveSessionsSheetState();
}

class _ActiveSessionsSheetState extends State<ActiveSessionsSheet> {
  List<AccountSession> _items = const [];
  bool _loading = true;
  bool _revokingAll = false;
  String? _revokingId;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final snap = await context.api.listSessions();
      if (!mounted) return;
      setState(() {
        _items = snap.items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.friendly;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Không tải được danh sách phiên đăng nhập.';
      });
    }
  }

  Future<void> _revokeOne(AccountSession session) async {
    if (_revokingId != null || _revokingAll) return;
    final confirmed = await confirmDialog(
      context,
      title: session.current ? 'Đăng xuất thiết bị này?' : 'Thu hồi phiên?',
      message: session.current
          ? 'Bạn sẽ bị đăng xuất khỏi thiết bị hiện tại và cần đăng nhập lại.'
          : 'Thiết bị "${session.deviceName}" sẽ không thể tiếp tục làm mới phiên đăng nhập.',
      confirmLabel: 'Thu hồi',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    Haptics.impact();
    setState(() => _revokingId = session.id);
    try {
      final res = await context.api.revokeSession(session.id);
      if (!mounted) return;
      if (res.current || session.current) {
        final auth = context.read<AuthState>();
        Navigator.of(context).pop();
        await auth.logout();
        AppNav.root(Routes.login);
        return;
      }
      setState(() {
        _items = _items.where((s) => s.id != session.id).toList();
        _revokingId = null;
      });
      showSnack(context, 'Đã thu hồi phiên đăng nhập.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _revokingId = null);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _revokingId = null);
      showSnack(context, 'Không thu hồi được phiên này.', isError: true);
    }
  }

  Future<void> _revokeOthers() async {
    if (_revokingAll || _revokingId != null) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Đăng xuất mọi thiết bị khác?',
      message: 'Tất cả phiên trên các thiết bị khác sẽ bị thu hồi ngay lập tức.',
      confirmLabel: 'Thu hồi tất cả',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    Haptics.impact();
    setState(() => _revokingAll = true);
    try {
      final count = await context.api.revokeOtherSessions();
      if (!mounted) return;
      setState(() => _revokingAll = false);
      showSnack(context, 'Đã thu hồi $count phiên đăng nhập khác.');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _revokingAll = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _revokingAll = false);
      showSnack(context, 'Không thể thu hồi các phiên khác.', isError: true);
    }
  }

  static IconData _platformIcon(String? platform) => switch (
    (platform ?? '').toLowerCase()
  ) {
    'ios' => Icons.phone_iphone_rounded,
    'android' => Icons.phone_android_rounded,
    'web' => Icons.language_rounded,
    _ => Icons.devices_other_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final otherCount = _items.where((s) => !s.current).length;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.sm,
          DnkSpacing.lg,
          DnkSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              icon: Icons.devices_rounded,
              title: 'Phiên đăng nhập đang hoạt động',
              onClose: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: CircularProgressIndicator(color: DnkColors.gold),
                ),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SecondaryButton(label: 'Thử lại', onPressed: _load),
                  ],
                ),
              )
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'Không có phiên đăng nhập đang hoạt động.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ),
              )
            else ...[
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final session = _items[index];
                    final busy = _revokingId == session.id;
                    return Container(
                      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(DnkRadius.md),
                        border: Border.all(
                          color: session.current
                              ? DnkColors.gold.withValues(alpha: 0.45)
                              : DnkColors.borderSoft,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _platformIcon(session.platform),
                            size: 20,
                            color: session.current
                                ? DnkColors.goldBright
                                : DnkColors.textSecondary,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        session.deviceName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'BeVietnamPro',
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: DnkColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (session.current) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: DnkColors.gold.withValues(
                                            alpha: 0.16,
                                          ),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'HIỆN TẠI',
                                          style: TextStyle(
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w800,
                                            color: DnkColors.goldBright,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if ((session.ip ?? '').isNotEmpty)
                                      'IP ${session.ip}',
                                    if (session.lastSeenAt != null)
                                      'Hoạt động ${timeAgo(session.lastSeenAt)}',
                                  ].join(' · '),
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
                          if (busy)
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: DnkColors.danger,
                                ),
                              ),
                            )
                          else
                            IconButton(
                              onPressed: () => _revokeOne(session),
                              tooltip: 'Thu hồi phiên',
                              icon: const Icon(
                                Icons.logout_rounded,
                                size: 18,
                                color: DnkColors.danger,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (otherCount > 0) ...[
                const SizedBox(height: 12),
                SecondaryButton(
                  label: _revokingAll
                      ? 'Đang thu hồi…'
                      : 'Đăng xuất $otherCount thiết bị khác',
                  icon: Icons.phonelink_erase_rounded,
                  danger: true,
                  onPressed: _revokingAll ? null : _revokeOthers,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 3. Privacy Settings sheet (`GET/PATCH /api/v1/me/privacy`)
// ============================================================================

class PrivacySettingsSheet extends StatefulWidget {
  const PrivacySettingsSheet({super.key});

  @override
  State<PrivacySettingsSheet> createState() => _PrivacySettingsSheetState();
}

class _PrivacySettingsSheetState extends State<PrivacySettingsSheet> {
  PrivacySettings _settings = const PrivacySettings();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await context.api.getPrivacySettings();
      if (!mounted) return;
      setState(() {
        _settings = data;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.friendly;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Không tải được cài đặt quyền riêng tư.';
      });
    }
  }

  Future<void> _patch({
    String? whoCanSeeProfile,
    String? whoCanMessage,
    String? whoCanInviteToMic,
    bool? hideOnlineStatus,
  }) async {
    if (_saving) return;
    Haptics.tap();
    final previous = _settings;
    setState(() {
      _saving = true;
      _settings = _settings.copyWith(
        whoCanSeeProfile: whoCanSeeProfile,
        whoCanMessage: whoCanMessage,
        whoCanInviteToMic: whoCanInviteToMic,
        hideOnlineStatus: hideOnlineStatus,
      );
    });
    try {
      final updated = await context.api.updatePrivacySettings(
        whoCanSeeProfile: whoCanSeeProfile,
        whoCanMessage: whoCanMessage,
        whoCanInviteToMic: whoCanInviteToMic,
        hideOnlineStatus: hideOnlineStatus,
      );
      if (!mounted) return;
      setState(() {
        _settings = updated;
        _saving = false;
      });
      showSnack(context, 'Đã cập nhật quyền riêng tư');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _settings = previous;
        _saving = false;
      });
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _settings = previous;
        _saving = false;
      });
      showSnack(context, 'Không lưu được cài đặt quyền riêng tư.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.sm,
        DnkSpacing.lg,
        DnkSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(
            icon: Icons.privacy_tip_outlined,
            title: 'Cài đặt quyền riêng tư',
            onClose: () => Navigator.of(context).pop(),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: CircularProgressIndicator(color: DnkColors.gold),
              ),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(
                children: [
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: DnkColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  SecondaryButton(label: 'Thử lại', onPressed: _load),
                ],
              ),
            )
          else ...[
            _PrivacyChoiceGroup(
              title: 'Ai có thể xem hồ sơ & bài viết',
              subtitle: 'Tài khoản riêng tư chỉ cho người theo dõi xem hồ sơ.',
              value: _settings.whoCanSeeProfile,
              enabled: !_saving,
              options: const [
                (value: 'everyone', label: 'Mọi người'),
                (value: 'followers', label: 'Người theo dõi'),
              ],
              onChanged: (v) => _patch(whoCanSeeProfile: v),
            ),
            const SizedBox(height: 12),
            _PrivacyChoiceGroup(
              title: 'Ai có thể nhắn tin cho bạn',
              subtitle: 'Áp dụng cho tin nhắn riêng (DM) và chat phòng Live của bạn.',
              value: _settings.whoCanMessage,
              enabled: !_saving,
              options: const [
                (value: 'everyone', label: 'Mọi người'),
                (value: 'followers', label: 'Người theo dõi'),
                (value: 'nobody', label: 'Không ai'),
              ],
              onChanged: (v) => _patch(whoCanMessage: v),
            ),
            const SizedBox(height: 12),
            _PrivacyChoiceGroup(
              title: 'Ai có thể mời bạn lên ghế mic',
              subtitle: 'Kiểm soát lời mời giao lưu trực tiếp trong phòng Live.',
              value: _settings.whoCanInviteToMic,
              enabled: !_saving,
              options: const [
                (value: 'everyone', label: 'Mọi người'),
                (value: 'followers', label: 'Người mình theo dõi'),
                (value: 'nobody', label: 'Không ai'),
              ],
              onChanged: (v) => _patch(whoCanInviteToMic: v),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.visibility_off_outlined,
                    size: 19,
                    color: DnkColors.gold,
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ẩn trạng thái trực tuyến',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Không hiển thị lần hoạt động gần nhất với người khác.',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _settings.hideOnlineStatus,
                    onChanged: _saving
                        ? null
                        : (v) => _patch(hideOnlineStatus: v),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PrivacyChoiceGroup extends StatelessWidget {
  const _PrivacyChoiceGroup({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final String value;
  final List<({String value, String label})> options;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13,
              fontWeight: FontWeight.w600,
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
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in options)
                GestureDetector(
                  onTap: (!enabled || opt.value == value)
                      ? null
                      : () => onChanged(opt.value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: opt.value == value
                          ? DnkColors.gold.withValues(alpha: 0.18)
                          : DnkColors.surface3,
                      borderRadius: BorderRadius.circular(DnkRadius.pill),
                      border: Border.all(
                        color: opt.value == value
                            ? DnkColors.gold
                            : DnkColors.borderSoft,
                      ),
                    ),
                    child: Text(
                      opt.label,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        fontWeight: opt.value == value
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: opt.value == value
                            ? DnkColors.goldBright
                            : DnkColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. Data Export sheet (`GET /api/v1/me/export`)
// ============================================================================

class DataExportSheet extends StatefulWidget {
  const DataExportSheet({super.key});

  @override
  State<DataExportSheet> createState() => _DataExportSheetState();
}

class _DataExportSheetState extends State<DataExportSheet> {
  Map<String, dynamic>? _payload;
  String _prettyJson = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await context.api.exportMyData();
      if (!mounted) return;
      const encoder = JsonEncoder.withIndent('  ');
      setState(() {
        _payload = data;
        _prettyJson = encoder.convert(data);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.friendly;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Không xuất được dữ liệu tài khoản lúc này.';
      });
    }
  }

  Future<void> _copyAll() async {
    if (_prettyJson.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _prettyJson));
    if (!mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép toàn bộ dữ liệu JSON vào bộ nhớ tạm.');
  }

  static int _countOf(dynamic value) => value is List ? value.length : 0;

  @override
  Widget build(BuildContext context) {
    final payload = _payload;
    final follows = payload?['follows'] is Map
        ? payload!['follows'] as Map
        : const <String, dynamic>{};
    final previewText = _prettyJson.length > 6000
        ? '${_prettyJson.substring(0, 6000)}\n\n… (đã rút gọn xem trước — nhấn Sao chép để lấy toàn bộ ${_prettyJson.length} ký tự)'
        : _prettyJson;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.sm,
          DnkSpacing.lg,
          DnkSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              icon: Icons.download_for_offline_outlined,
              title: 'Tải dữ liệu của tôi',
              onClose: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: DnkColors.gold),
                    SizedBox(height: 12),
                    Text(
                      'Đang tổng hợp dữ liệu cá nhân…',
                      style: TextStyle(
                        fontSize: 12,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: DnkColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    SecondaryButton(label: 'Thử lại', onPressed: _load),
                  ],
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _SummaryChip('Bài viết', _countOf(payload?['posts'])),
                  _SummaryChip('Bình luận', _countOf(payload?['comments'])),
                  _SummaryChip('Theo dõi', _countOf(follows['following'])),
                  _SummaryChip('Người theo dõi', _countOf(follows['followers'])),
                  _SummaryChip('Phòng Live', _countOf(payload?['rooms'])),
                  _SummaryChip('Giao dịch', _countOf(payload?['transactions'])),
                  _SummaryChip('Phiên', _countOf(payload?['sessions'])),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: DnkColors.ink,
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    border: Border.all(color: DnkColors.borderSoft),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      previewText,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        height: 1.45,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: 'Sao chép toàn bộ JSON',
                icon: Icons.copy_all_rounded,
                onPressed: _copyAll,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip(this.label, this.count);

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Text(
        '$label: $count',
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: DnkColors.textSecondary,
        ),
      ),
    );
  }
}

// ============================================================================
// 5. Account Deletion sheet (`DELETE /api/v1/me/delete`)
// ============================================================================

/// Store-mandatory permanent account deletion sheet matching
/// `DELETE /api/v1/me/delete { confirmPhrase: "XÓA TÀI KHOẢN", password? }`.
class DeleteAccountSheet extends StatefulWidget {
  const DeleteAccountSheet({super.key});

  @override
  State<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<DeleteAccountSheet> {
  final TextEditingController _phrase = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _obscure = true;
  bool _deleting = false;

  @override
  void dispose() {
    _phrase.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_deleting) return;
    final phrase = _phrase.text.trim();
    if (phrase.isEmpty) {
      showSnack(
        context,
        'Vui lòng nhập cụm xác nhận "$kDeleteAccountConfirmPhrase".',
        isError: true,
      );
      return;
    }

    final doubleConfirmed = await confirmDialog(
      context,
      title: 'Xác nhận xoá vĩnh viễn?',
      message:
          'Hành động này không thể hoàn tác. Toàn bộ hồ sơ, bài viết, phiên đăng nhập và số dư sẽ bị xoá hoặc ẩn danh.',
      confirmLabel: 'Xoá tài khoản',
      destructive: true,
    );
    if (!doubleConfirmed || !mounted) return;

    Haptics.heavy();
    setState(() => _deleting = true);
    final auth = context.read<AuthState>();
    try {
      await context.api.deleteMyAccount(
        confirmPhrase: phrase,
        password: _password.text.isEmpty ? null : _password.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await auth.completeAccountDeleted();
      AppNav.root(Routes.login);
      AppNav.snack('Tài khoản của bạn đã được xoá.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showSnack(context, 'Không thể xoá tài khoản lúc này.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.read<AuthState>().user;
    final likelyHasPassword = user?.provider != 'google';
    return SingleChildScrollView(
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
          _SheetHeader(
            icon: Icons.delete_forever_rounded,
            iconColor: DnkColors.danger,
            title: 'Xoá tài khoản',
            onClose: () => Navigator.of(context).pop(),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: DnkColors.danger.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(
                color: DnkColors.danger.withValues(alpha: 0.42),
              ),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cảnh báo: Không thể khôi phục sau khi xoá',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.danger,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  '• Hồ sơ, ảnh đại diện, email và tên đăng nhập sẽ bị ẩn danh vĩnh viễn.\n'
                  '• Bài viết, bình luận, theo dõi, thiết bị và toàn bộ phiên đăng nhập bị huỷ.\n'
                  '• Kim cương còn lại sẽ được đặt về 0. Hãy tải dữ liệu trước nếu cần lưu trữ.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          DnkTextField(
            controller: _phrase,
            label: 'Nhập "$kDeleteAccountConfirmPhrase" để xác nhận',
            hint: kDeleteAccountConfirmPhrase,
            icon: Icons.warning_amber_rounded,
          ),
          const SizedBox(height: 12),
          DnkTextField(
            controller: _password,
            label: likelyHasPassword
                ? 'Mật khẩu hiện tại'
                : 'Mật khẩu (chỉ cần nếu bạn đặt mật khẩu)',
            hint: 'Nhập mật khẩu tài khoản',
            obscure: _obscure,
            icon: Icons.lock_outline_rounded,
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
          const SizedBox(height: 18),
          SecondaryButton(
            label: _deleting ? 'Đang xoá tài khoản…' : 'Xoá tài khoản vĩnh viễn',
            icon: Icons.delete_forever_rounded,
            danger: true,
            onPressed: _deleting ? null : _submit,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.icon,
    required this.title,
    required this.onClose,
    this.iconColor = DnkColors.gold,
  });

  final IconData icon;
  final String title;
  final VoidCallback onClose;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: iconColor),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: DnkColors.textPrimary,
            ),
          ),
        ),
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded, size: 19),
        ),
      ],
    );
  }
}
