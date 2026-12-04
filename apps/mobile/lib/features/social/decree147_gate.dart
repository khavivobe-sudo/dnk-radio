import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import 'v6_social_retention_widgets.dart';

/// True when [error] is the server's Decree 147 gate (403 carrying
/// `details.decree147` = `PHONE_OTP_REQUIRED` | `GUARDIAN_CONSENT_REQUIRED`).
///
/// A plain 403 (blocked, not the author, …) is NOT a Decree 147 error — the
/// OTP sheet must only open when the server explicitly asks for it.
bool isDecree147Error(Object error) =>
    error is ApiException &&
    error.statusCode == 403 &&
    error.details?['decree147'] != null;

/// Opens the shared phone-OTP sheet when [error] is a Decree 147 gate.
///
/// Returns `true` when the error was handled here (the caller should not show
/// its own snackbar). The UGC action itself is NOT retried automatically: the
/// user taps "Đăng" again once verified, which keeps the flow predictable.
Future<bool> handleDecree147Error(BuildContext context, Object error) async {
  if (!isDecree147Error(error)) return false;
  final api = context.api;
  final verified = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DnkColors.surface,
    builder: (_) => Decree147PhoneOtpSheet(
      onRequestOtp: (phone, birthYear, guardianPhone) async {
        final res = await api.requestVietnamPhoneOtp(
          phone: phone,
          birthYear: birthYear,
          guardianPhone: guardianPhone,
        );
        return '${res['challengeId'] ?? ''}';
      },
      onVerifyOtp: (cid, otp) =>
          api.verifyVietnamPhoneOtp(challengeId: cid, code: otp),
    ),
  );
  if (verified == true && context.mounted) {
    showSnack(context, 'Đã xác thực số điện thoại. Bạn có thể thử lại ngay.');
  }
  return true;
}
