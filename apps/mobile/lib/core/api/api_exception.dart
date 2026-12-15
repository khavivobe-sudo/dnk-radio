import 'dart:convert';

/// Structural interface implemented by [ApiException] so presentation widgets can
/// render a friendly message without importing the API layer.
abstract interface class ApiExceptionLike {
  /// Vietnamese, user-facing message.
  String get friendly;
}

/// A normalised API/WebSocket failure with a stable machine code.
class ApiException implements Exception, ApiExceptionLike {
  ApiException({
    required this.code,
    required this.message,
    this.statusCode = 0,
    this.details,
  });

  final String code;
  final String message;
  final int statusCode;
  final Map<String, dynamic>? details;

  /// Server's own backoff hint from the `Retry-After` header, when it sent one.
  ///
  /// Set by the API client after a response and read by the retry loop; it is
  /// **not** part of the wire contract. `null` means "no hint, use backoff".
  Duration? retryAfter;

  bool get isNetwork => code == 'NETWORK_ERROR';
  bool get isUnauthorized => code == 'UNAUTHORIZED' || code == 'TOKEN_EXPIRED';
  bool get isBanned => code == 'ACCOUNT_BANNED';
  bool get isInsufficientDiamonds => code == 'INSUFFICIENT_DIAMONDS';
  bool get isRoomGone => code == 'ROOM_ENDED' || code == 'STREAM_STOPPED';
  bool get isRateLimited => code == 'RATE_LIMITED';

  static final RegExp _controlAndBidiRe =
      RegExp(r'[\x00-\x1F\x7F\u200E\u200F\u202A-\u202E\u2066-\u2069]');
  static final RegExp _internalLeakRe = RegExp(
    r'(select\s+.+\s+from|insert\s+into|update\s+.+\s+set|delete\s+from|'
    r'sqlite|postgres|prisma|sequelize|typeorm|stack\s*trace|syntaxerror|'
    r'referenceerror|typeerror|rangeerror|socketexception|clientexception|'
    r'formatexception|errno|econnrefused|etimedout|enotfound|'
    r'<!doctype|<html\b|</html|</script|file://|/app/src/|/usr/|\\src\\|c:\\|'
    r'at\s+\S+\s*\([^)]+:\d+|apiexception\()',
    caseSensitive: false,
  );

  /// Sanitizes a server or exception string before displaying it to end users.
  /// Any internal stack trace, SQL diagnostic, HTML error page, or filesystem
  /// path is replaced with [fallback].
  static String _safeUserText(String raw, String fallback, {int maxLength = 220}) {
    final cleaned = raw.replaceAll(_controlAndBidiRe, ' ').trim();
    if (cleaned.isEmpty || _internalLeakRe.hasMatch(cleaned)) {
      return fallback;
    }
    if (cleaned.length > maxLength) {
      return '${cleaned.substring(0, maxLength)}…';
    }
    return cleaned;
  }

  /// Translates any thrown [error] into a safe Vietnamese message for SnackBars
  /// and dialogs without ever leaking Dart exceptions, stack traces, or SQL.
  static String friendlyMessage(
    Object error, {
    String fallback = 'Đã xảy ra lỗi, vui lòng thử lại.',
  }) {
    if (error is ApiExceptionLike) return error.friendly;
    return fallback;
  }

  /// Vietnamese-first message for the snackbar layer.
  @override
  String get friendly {
    if (code == 'INTERNAL' || statusCode >= 500) {
      return 'Máy chủ đang bận, vui lòng thử lại sau.';
    }
    switch (code) {
      case 'NETWORK_ERROR':
        return 'Không kết nối được máy chủ. Vui lòng kiểm tra mạng và thử lại.';
      case 'UNAUTHORIZED':
        return _safeUserText(
          message,
          'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        );
      case 'TOKEN_EXPIRED':
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
      case 'SESSION_REPLACED':
        return 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.';
      case 'ACCOUNT_BANNED':
        final rawReason = details?['reason']?.toString() ?? '';
        final safeReason = rawReason.isEmpty
            ? ''
            : _safeUserText(rawReason, '', maxLength: 160);
        return safeReason.isNotEmpty
            ? 'Tài khoản của bạn đã bị khóa. $safeReason'
            : 'Tài khoản của bạn đã bị khóa.';
      case 'INSUFFICIENT_DIAMONDS':
        return 'Bạn không đủ Kim Cương để thực hiện giao dịch này.';
      case 'ROOM_ENDED':
        return 'Phòng Live đã kết thúc.';
      case 'STREAM_STOPPED':
        return 'Phòng Live đã bị Ban quản trị dừng.';
      case 'ROOM_FULL':
        return 'Phòng đã đủ người tham gia.';
      case 'RATE_LIMITED':
        return _safeUserText(
          message,
          'Bạn thao tác quá nhanh, vui lòng thử lại sau ít giây.',
        );
      case 'VALIDATION_ERROR':
        return _safeUserText(message, 'Dữ liệu không hợp lệ.');
      default:
        return _safeUserText(message, 'Đã xảy ra lỗi, vui lòng thử lại.');
    }
  }

  factory ApiException.network() =>
      ApiException(code: 'NETWORK_ERROR', message: 'Cannot reach server');

  factory ApiException.fromHttp(int status, String body) {
    Map<String, dynamic>? error;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        error = (decoded['error'] as Map).map((k, v) => MapEntry('$k', v));
      }
    } catch (_) {
      // keep null
    }
    final code = (error?['code'] as String?) ?? _codeForStatus(status);
    final message = (error?['message'] as String?) ?? '';
    final details = error?['details'];
    return ApiException(
      code: code,
      message: message,
      statusCode: status,
      details: details is Map ? details.map((k, v) => MapEntry('$k', v)) : null,
    );
  }

  static String _codeForStatus(int status) {
    switch (status) {
      case 400:
        return 'VALIDATION_ERROR';
      case 401:
        return 'UNAUTHORIZED';
      case 402:
        return 'INSUFFICIENT_DIAMONDS';
      case 403:
        return 'FORBIDDEN';
      case 404:
        return 'NOT_FOUND';
      case 409:
        return 'CONFLICT';
      case 410:
        return 'ROOM_ENDED';
      case 429:
        return 'RATE_LIMITED';
      default:
        return status >= 500 ? 'INTERNAL' : 'UNKNOWN';
    }
  }

  @override
  String toString() => 'ApiException($statusCode $code: $message)';
}
