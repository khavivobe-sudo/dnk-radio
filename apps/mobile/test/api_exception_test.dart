import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiException.fromHttp', () {
    test('parses the contract error envelope', () {
      final e = ApiException.fromHttp(
        402,
        '{"error":{"code":"INSUFFICIENT_DIAMONDS","message":"Không đủ kim cương","details":{"required":100,"balance":40}}}',
      );
      expect(e.code, 'INSUFFICIENT_DIAMONDS');
      expect(e.statusCode, 402);
      expect(e.isInsufficientDiamonds, isTrue);
      expect(e.details?['required'], 100);
      expect(e.friendly, contains('Kim Cương'));
    });

    test('falls back to a status-derived code for a non-JSON body', () {
      final e = ApiException.fromHttp(404, '<html>not found</html>');
      expect(e.code, 'NOT_FOUND');
    });

    test('maps the auth / moderation codes', () {
      expect(ApiException.fromHttp(401, '').isUnauthorized, isTrue);
      expect(ApiException.fromHttp(403, '{"error":{"code":"ACCOUNT_BANNED"}}').isBanned, isTrue);
      expect(ApiException.fromHttp(410, '').isRoomGone, isTrue);
      expect(ApiException.fromHttp(429, '').isRateLimited, isTrue);
      expect(ApiException.fromHttp(500, '').code, 'INTERNAL');
    });

    test('banned friendly message includes the ban reason', () {
      final e = ApiException.fromHttp(
        403,
        '{"error":{"code":"ACCOUNT_BANNED","message":"banned","details":{"reason":"Spam"}}}',
      );
      expect(e.friendly, contains('Spam'));
    });
  });

  group('ApiException.network', () {
    test('is a friendly offline error', () {
      final e = ApiException.network();
      expect(e.isNetwork, isTrue);
      expect(e.friendly, contains('mạng'));
    });
  });

  group('ApiException.toApiExceptionLike', () {
    test('implements the structural interface used by ErrorView', () {
      final e = ApiException(code: 'VALIDATION_ERROR', message: 'Tên phòng quá dài');
      expect(e.friendly, 'Tên phòng quá dài');
    });
  });
}
