import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../theme/app_colors.dart';
import 'offline_banner.dart';

/// What kind of failure a screen is looking at, which decides the copy and the
/// action button.
///
/// Classifying up front is what stops the app showing a raw
/// `ApiException(500 INTERNAL: ...)` to a user: every call site hands over the
/// error object, this file decides how to *speak* about it.
enum ErrorKind {
  /// The device cannot reach the server at all.
  network,

  /// The server answered but is unhealthy (5xx), or the request timed out.
  server,

  /// The thing being asked for does not exist (404/410), or the room ended.
  notFound,

  /// The session is gone (401) — the fix is to sign in again, not to retry.
  unauthorized,

  /// Too many requests (429); retrying immediately will fail again.
  rateLimited,

  /// Anything else: show the server's own message, which is already Vietnamese.
  unknown;

  /// Maps an arbitrary thrown object to a kind.
  ///
  /// Recognises [ApiException] structurally (via [ApiExceptionLike] + the
  /// concrete type when available) and falls back to unknown. Deliberately
  /// tolerant: a non-Api error must never crash the error screen itself.
  static ErrorKind of(Object? error) {
    if (error == null) return ErrorKind.unknown;
    if (error is ApiException) {
      if (error.isNetwork) return ErrorKind.network;
      if (error.isUnauthorized) return ErrorKind.unauthorized;
      if (error.isRateLimited) return ErrorKind.rateLimited;
      if (error.isRoomGone) return ErrorKind.notFound;
      switch (error.code) {
        case 'NOT_FOUND':
        case 'GONE':
          return ErrorKind.notFound;
        case 'INTERNAL':
        case 'UNAVAILABLE':
          return ErrorKind.server;
      }
      if (error.statusCode >= 500) return ErrorKind.server;
      if (error.statusCode == 404 || error.statusCode == 410) {
        return ErrorKind.notFound;
      }
      if (error.statusCode == 429) return ErrorKind.rateLimited;
      return ErrorKind.unknown;
    }
    // A plain timeout from `Future.timeout` or a socket error.
    final text = error.toString().toLowerCase();
    if (text.contains('timeout') || text.contains('socket')) {
      return ErrorKind.network;
    }
    return ErrorKind.unknown;
  }
}

/// Friendly, illustrated error state (v3.6 UX).
///
/// Replaces the previous behaviour of surfacing raw error text. Three things
/// change depending on what went wrong:
///
///  * **copy** — "Không có kết nối mạng" / "Máy chủ đang bảo trì" / "Không tìm
///    thấy" / "Phiên đăng nhập đã hết hạn";
///  * **illustration** — a painted glyph per kind (no asset, so it always ships);
///  * **action** — "Thử lại" for transient failures, "Về trang chủ" for a
///    missing resource, and nothing for 429 (retrying just burns another call).
///
/// Network failures delegate to [OfflineEmptyState] so the app has exactly one
/// "you are offline" visual, not two that drift apart.
///
/// ```dart
/// ErrorStateView(
///   error: _error,
///   onRetry: _load,
///   onHome: () => Navigator.of(context).maybePop(),
/// )
/// ```
class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    super.key,
    required this.error,
    this.onRetry,
    this.onHome,
    this.compact = false,
    this.title,
  });

  final Object? error;
  final VoidCallback? onRetry;
  final VoidCallback? onHome;
  final bool compact;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final kind = ErrorKind.of(error);

    // One offline visual for the whole app.
    if (kind == ErrorKind.network) {
      return OfflineEmptyState(onRetry: onRetry);
    }

    final copy = _copyFor(kind, error);
    final action = _actionFor(kind);

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 30,
          vertical: compact ? 20 : 40,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _ErrorGlyph(kind: kind, size: compact ? 54 : 74),
            SizedBox(height: compact ? 12 : 18),
            Text(
              title ?? copy.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 14 : 16,
                fontWeight: FontWeight.w700,
                height: 1.3,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              copy.message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 11.5 : 12.5,
                height: 1.5,
                color: DnkColors.textSecondary.withValues(alpha: 0.85),
              ),
            ),
            if (action.label != null) ...<Widget>[
              SizedBox(height: compact ? 14 : 20),
              TextButton.icon(
                onPressed: action.isHome ? onHome : onRetry,
                icon: Icon(action.icon, size: 16),
                label: Text(action.label!),
                style: TextButton.styleFrom(
                  foregroundColor: DnkColors.goldBright,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  _ErrorCopy _copyFor(ErrorKind kind, Object? error) {
    switch (kind) {
      case ErrorKind.network:
        return const _ErrorCopy('Không có kết nối mạng', 'Kiểm tra Wi-Fi hoặc dữ liệu di động rồi thử lại.');
      case ErrorKind.server:
        return const _ErrorCopy('Máy chủ đang bảo trì', 'Chúng tôi đang khắc phục. Bạn thử lại sau ít phút nhé.');
      case ErrorKind.notFound:
        return const _ErrorCopy('Không tìm thấy', 'Nội dung này có thể đã bị xoá hoặc không còn tồn tại.');
      case ErrorKind.unauthorized:
        return const _ErrorCopy('Phiên đăng nhập đã hết hạn', 'Vui lòng đăng nhập lại để tiếp tục.');
      case ErrorKind.rateLimited:
        return const _ErrorCopy('Bạn thao tác hơi nhanh', 'Chờ một chút rồi thử lại nhé — chúng tôi không muốn bạn bị chặn.');
      case ErrorKind.unknown:
        // The server's own message is already Vietnamese and more specific than
        // anything generic we could invent here.
        final message =
            error is ApiExceptionLike ? error.friendly : 'Đã xảy ra lỗi, vui lòng thử lại.';
        return _ErrorCopy('Có gì đó không ổn', message);
    }
  }

  _ErrorAction _actionFor(ErrorKind kind) {
    switch (kind) {
      case ErrorKind.notFound:
        return const _ErrorAction('Về trang chủ', Icons.home_outlined, isHome: true);
      case ErrorKind.rateLimited:
      case ErrorKind.unauthorized:
        // Retrying a 429 immediately fails again; a 401 needs the login flow.
        return const _ErrorAction(null, Icons.refresh_rounded);
      default:
        return const _ErrorAction('Thử lại', Icons.refresh_rounded);
    }
  }
}

class _ErrorCopy {
  const _ErrorCopy(this.title, this.message);
  final String title;
  final String message;
}

class _ErrorAction {
  const _ErrorAction(this.label, this.icon, {this.isHome = false});
  final String? label;
  final IconData icon;
  final bool isHome;
}

/// Hand-painted glyph per error kind.
///
/// Painted rather than an icon font so it matches the app's line weight and
/// carries the gold accent; the shape alone tells the reader what happened
/// before they read a word.
class _ErrorGlyph extends StatelessWidget {
  const _ErrorGlyph({required this.kind, required this.size});

  final ErrorKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ErrorGlyphPainter(kind: kind)),
    );
  }
}

class _ErrorGlyphPainter extends CustomPainter {
  _ErrorGlyphPainter({required this.kind});

  final ErrorKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = Offset(w / 2, h / 2);
    final gold = DnkColors.gold;
    final faint = DnkColors.gold.withValues(alpha: 0.18);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = faint
      ..isAntiAlias = true;
    canvas.drawCircle(c, w * 0.46, ring);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = gold.withValues(alpha: 0.75)
      ..isAntiAlias = true;

    switch (kind) {
      case ErrorKind.server:
        // A wrench/arch: the house is being repaired.
        final arch = Path()
          ..moveTo(w * 0.28, h * 0.70)
          ..lineTo(w * 0.28, h * 0.46)
          ..cubicTo(w * 0.28, h * 0.22, w * 0.72, h * 0.22, w * 0.72, h * 0.46)
          ..lineTo(w * 0.72, h * 0.70);
        canvas.drawPath(arch, stroke);
        final base = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..color = gold.withValues(alpha: 0.35);
        canvas.drawLine(Offset(w * 0.22, h * 0.70), Offset(w * 0.78, h * 0.70), base);
        break;
      case ErrorKind.notFound:
        // A magnifier over a missing page.
        final lens = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = gold.withValues(alpha: 0.75)
          ..isAntiAlias = true;
        canvas.drawCircle(Offset(w * 0.44, h * 0.42), w * 0.17, lens);
        canvas.drawLine(
          Offset(w * 0.56, h * 0.55),
          Offset(w * 0.70, h * 0.70),
          stroke,
        );
        break;
      case ErrorKind.unauthorized:
        // A keyhole: you are outside, the door needs a key.
        final body = Path()
          ..moveTo(w * 0.34, h * 0.70)
          ..lineTo(w * 0.34, h * 0.48)
          ..cubicTo(w * 0.34, h * 0.30, w * 0.66, h * 0.30, w * 0.66, h * 0.48)
          ..lineTo(w * 0.66, h * 0.70);
        canvas.drawPath(body, stroke);
        canvas.drawCircle(Offset(w * 0.5, h * 0.45), w * 0.055, stroke);
        break;
      case ErrorKind.rateLimited:
        // An hourglass.
        final hour = Path()
          ..moveTo(w * 0.36, h * 0.28)
          ..lineTo(w * 0.64, h * 0.28)
          ..lineTo(w * 0.5, h * 0.50)
          ..lineTo(w * 0.64, h * 0.72)
          ..lineTo(w * 0.36, h * 0.72)
          ..lineTo(w * 0.5, h * 0.50)
          ..close();
        canvas.drawPath(hour, stroke);
        break;
      case ErrorKind.network:
      case ErrorKind.unknown:
        // A broken chain link: something interrupted the connection.
        final link1 = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(w * 0.41, h * 0.42), width: w * 0.30, height: w * 0.20),
              Radius.circular(w * 0.10),
            ),
          );
        final link2 = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(w * 0.59, h * 0.58), width: w * 0.30, height: w * 0.20),
              Radius.circular(w * 0.10),
            ),
          );
        canvas.drawPath(link1, stroke);
        canvas.drawPath(link2, stroke);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ErrorGlyphPainter old) => old.kind != kind;
}
