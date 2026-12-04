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

  /// Vietnamese-first message for the snackbar layer.
  @override
  String get friendly {
    switch (code) {
      case 'NETWORK_ERROR':
        return 'Không kết nối được máy chủ. Vui lòng kiểm tra mạng và thử lại.';
      case 'UNAUTHORIZED':
        return message.isNotEmpty
            ? message
            : 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
      case 'TOKEN_EXPIRED':
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
      case 'ACCOUNT_BANNED':
        return 'Tài khoản của bạn đã bị khóa. ${details?['reason'] ?? ''}'.trim();
      case 'INSUFFICIENT_DIAMONDS':
        return 'Bạn không đủ Kim Cương để thực hiện giao dịch này.';
      case 'ROOM_ENDED':
        return 'Phòng Live đã kết thúc.';
      case 'STREAM_STOPPED':
        return 'Phòng Live đã bị Ban quản trị dừng.';
      case 'ROOM_FULL':
        return 'Phòng đã đủ người tham gia.';
      case 'RATE_LIMITED':
        return 'Bạn thao tác quá nhanh, vui lòng thử lại sau ít giây.';
      case 'VALIDATION_ERROR':
        return message.isNotEmpty ? message : 'Dữ liệu không hợp lệ.';
      default:
        return message.isNotEmpty ? message : 'Đã xảy ra lỗi, vui lòng thử lại.';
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
