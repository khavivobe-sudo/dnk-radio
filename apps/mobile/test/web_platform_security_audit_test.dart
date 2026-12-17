import 'dart:convert';
import 'dart:io';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/config/app_config.dart';
import 'package:dnk_radio/core/config/server_config.dart';
import 'package:dnk_radio/core/platform/app_links.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingClearStore extends LocalStore {
  _ThrowingClearStore(super.prefs);

  int clearAttempts = 0;

  @override
  Future<void> clearSession() async {
    clearAttempts++;
    throw StateError('Simulated browser storage SecurityError');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Web asset static security hardening audit (apps/mobile/web/*)', () {
    final webDir = Directory('web');

    test('index.html has zero inline scripts and loads strict local bootstrap files', () {
      final html = File('${webDir.path}/index.html').readAsStringSync();
      final scriptRe = RegExp(r'<script\b([^>]*)>([\s\S]*?)<\/script>', caseSensitive: false);
      final scriptMatches = scriptRe.allMatches(html).toList();
      expect(scriptMatches.length, greaterThanOrEqualTo(4));
      for (final m in scriptMatches) {
        expect(m.group(1), matches(RegExp(r'\bsrc=', caseSensitive: false)));
        expect((m.group(2) ?? '').trim(), isEmpty);
      }
      expect(html, contains('src="boot-config.js"'));
      expect(html, contains('src="web-platform.js"'));
      expect(html, contains('src="splash-hide.js"'));
    });

    test('all JS files enforce strict equality, zero dangerous sinks, and frozen globals', () {
      final jsFiles = ['boot-config.js', 'web-platform.js', 'splash-hide.js', 'flutter_bootstrap.js'];
      final looseEqRe = RegExp(r'[^=!]==[^=]|[^!]!=[^=]');
      final dangerousSinkRe = RegExp(
        r'\b(innerHTML|outerHTML|document\.write|eval\s*\(|new\s+Function|debugger)\b',
      );
      for (final name in jsFiles) {
        final src = File('${webDir.path}/$name').readAsStringSync();
        expect(
          looseEqRe.hasMatch(src),
          isFalse,
          reason: '$name must not use loose == or != comparisons',
        );
        expect(
          dangerousSinkRe.hasMatch(src),
          isFalse,
          reason: '$name must not contain dangerous DOM/eval/debugger sinks',
        );
        if (name != 'boot-config.js') {
          expect(
            src.contains('console.log'),
            isFalse,
            reason: '$name must not contain console.log statements',
          );
        }
      }

      final bootCfg = File('${webDir.path}/boot-config.js').readAsStringSync();
      expect(bootCfg, contains("Object.freeze({ canvasKitBaseUrl: 'canvaskit/' })"));
      expect(bootCfg, contains("document.documentElement.style.display = 'none'"));

      final webPlatform = File('${webDir.path}/web-platform.js').readAsStringSync();
      expect(webPlatform, contains('Object.freeze('));
      expect(webPlatform, contains('normalizeTrustedExternal'));
      expect(webPlatform, contains('sanitizeArtworkUrl'));
      expect(webPlatform, contains('hasEncodedTraversal'));
      expect(webPlatform, contains('opened.opener = null'));

      final splash = File('${webDir.path}/splash-hide.js').readAsStringSync();
      expect(splash, contains('{ once: true }'));
    });

    test('manifest.json is valid JSON with zero secrets and safe start_url', () {
      final raw = File('${webDir.path}/manifest.json').readAsStringSync();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      expect(decoded['start_url'], '.');
      expect(decoded['display'], 'standalone');
      expect(raw.toLowerCase(), isNot(contains('service' '_role')));
      expect(raw.toLowerCase(), isNot(contains('secret')));
    });
  });

  group('ServerConfig production Web endpoint pinning & URL validation', () {
    test('disallows custom endpoint overrides on production web, allows native & debug', () {
      expect(ServerConfig.isCustomEndpointOverrideAllowed(isWeb: true, isDebug: false), isFalse);
      expect(ServerConfig.isCustomEndpointOverrideAllowed(isWeb: true, isDebug: true), isTrue);
      expect(ServerConfig.isCustomEndpointOverrideAllowed(isWeb: false, isDebug: false), isTrue);
      expect(ServerConfig.isCustomEndpointOverrideAllowed(isWeb: false, isDebug: true), isTrue);
    });

    test('rejects credentials, dangerous schemes, and whitespace in API/WS URLs', () {
      expect(ServerConfig.validateApiForTest('https://api.dnkradio.app'), isNull);
      expect(ServerConfig.validateApiForTest('http://192.168.1.10:8080'), isNull);
      expect(ServerConfig.validateApiForTest('192.168.1.10:8080'), isNull);
      expect(ServerConfig.validateApiForTest('https://user:pass@evil.com'), isNotNull);
      expect(ServerConfig.validateApiForTest('javascript:alert(1)'), isNotNull);
      expect(ServerConfig.validateApiForTest('file:///etc/passwd'), isNotNull);
      expect(ServerConfig.validateApiForTest('https://evil.com\r\nX-Inject: 1'), isNotNull);

      expect(ServerConfig.validateWsForTest('wss://api.dnkradio.app/rt'), isNull);
      expect(ServerConfig.validateWsForTest('ws://user:pass@evil.com/rt'), isNotNull);
      expect(ServerConfig.validateWsForTest('javascript:alert(1)'), isNotNull);
    });

    test('defaults production builds to https://app.dunukha.store and detects stale localhost overrides', () {
      expect(AppConfig.baseApiUrl, 'https://app.dunukha.store');
      expect(AppConfig.wsUrl, 'wss://app.dunukha.store/rt');
      expect(AppConfig.socketIoOrigin, 'https://app.dunukha.store');

      expect(ServerConfig.isStaleLocalhostUrl('http://localhost:8080'), isTrue);
      expect(ServerConfig.isStaleLocalhostUrl('ws://127.0.0.1:8080/rt'), isTrue);
      expect(ServerConfig.isStaleLocalhostUrl('http://[::1]:8080'), isTrue);
      expect(ServerConfig.isStaleLocalhostUrl('http://0.0.0.0:8080'), isTrue);
      expect(ServerConfig.isStaleLocalhostUrl('https://app.dunukha.store'), isFalse);
    });
  });

  group('AppLinks native & web deep-link traversal defense', () {
    test('rejects path traversal, percent-encoding, SQLi, XSS, and extra segments', () {
      expect(AppLinks.roomIdOf('dnkradio://live/room_1234'), 'room_1234');
      expect(AppLinks.dmConversationIdOf('dnkradio://dm/conv_42'), 'conv_42');

      for (final malicious in [
        'dnkradio://live/../../admin',
        'dnkradio://live/..%2F..%2Fadmin',
        'dnkradio://live/room_1234/extra',
        'dnkradio://live/create',
        'dnkradio://live/room',
        "dnkradio://live/' OR '1'='1",
        'dnkradio://live/<img src=x onerror=alert(1)>',
        'dnkradio://live/ab',
        'dnkradio://live/${'a' * 80}',
      ]) {
        expect(AppLinks.roomIdOf(malicious), isNull, reason: 'Should reject $malicious');
      }

      for (final maliciousDm in [
        'dnkradio://dm/../../users',
        'dnkradio://dm/..%2fadmin',
        'dnkradio://dm/conv_42/messages',
        'dnkradio://dm/<script>alert(1)</script>',
        'dnkradio://dm/ab',
      ]) {
        expect(AppLinks.dmConversationIdOf(maliciousDm), isNull, reason: 'Should reject $maliciousDm');
      }

      expect(
        AppLinks.roomIdFromWebUri(
          Uri.parse('https://dnk-api-production.up.railway.app/rooms/room_1234/../../admin'),
        ),
        isNull,
      );
    });
  });

  group('ApiException error redaction & UI leak prevention', () {
    test('always redacts 5xx/INTERNAL, SQL, stack trace, HTML, and Dart exception details', () {
      final e500 = ApiException.fromHttp(
        500,
        '{"error":{"code":"INTERNAL","message":"SQLITE_ERROR: SELECT * FROM users WHERE password_hash=..."}}',
      );
      expect(e500.friendly, 'Máy chủ đang bận, vui lòng thử lại sau.');
      expect(e500.friendly, isNot(contains('SQLITE')));
      expect(e500.friendly, isNot(contains('SELECT')));

      final eStack = ApiException(
        code: 'UNKNOWN',
        message: 'TypeError: Cannot read properties of null at /app/src/routes/auth.ts:42',
        statusCode: 400,
      );
      expect(eStack.friendly, 'Đã xảy ra lỗi, vui lòng thử lại.');

      final eHtml = ApiException(
        code: 'UNKNOWN',
        message: '<!DOCTYPE html><html><body>502 Bad Gateway</body></html>',
        statusCode: 400,
      );
      expect(eHtml.friendly, 'Đã xảy ra lỗi, vui lòng thử lại.');

      expect(
        ApiException.friendlyMessage(StateError('secret internal path C:\\repo\\secret.dart')),
        'Đã xảy ra lỗi, vui lòng thử lại.',
      );
      expect(
        ApiException.friendlyMessage(
          ApiException(code: 'VALIDATION_ERROR', message: 'Tên phòng không hợp lệ'),
        ),
        'Tên phòng không hợp lệ',
      );

      final banned = ApiException(
        code: 'ACCOUNT_BANNED',
        message: 'banned',
        statusCode: 403,
        details: {'reason': 'Vi phạm quy định\u202Eẩn'},
      );
      expect(banned.friendly, contains('Vi phạm quy định'));
      expect(banned.friendly, isNot(contains('\u202E')));
    });
  });

  group('AuthState logout & session hygiene + cryptographic deviceId', () {
    test('logout calls /api/v1/auth/logout and wipes in-memory state even if network & storage fail', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dnk.access_token': 'acc-tok-123',
        'dnk.refresh_token': 'ref-tok-456',
        'dnk.user_json': jsonEncode({
          'id': 'u-1',
          'displayName': 'Listener',
          'role': 'user',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final store = _ThrowingClearStore(prefs);
      var logoutEndpointCalled = false;
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/auth/logout' && req.method == 'POST') {
          logoutEndpointCalled = true;
          return http.Response('{"error":{"code":"INTERNAL","message":"db down"}}', 500);
        }
        return http.Response('{}', 200);
      });
      final clock = ClockSync();
      final api = ApiClient(
        baseUrl: 'https://dnk.test',
        store: store,
        clock: clock,
        httpClient: client,
      );
      api.applySession(accessToken: 'acc-tok-123', refreshToken: 'ref-tok-456');
      final socket = SocketClient(clock: clock);
      final settings = AppSettings(store);
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);

      await auth.logout();

      expect(logoutEndpointCalled, isTrue);
      expect(store.clearAttempts, greaterThanOrEqualTo(1));
      expect(api.hasSession, isFalse);
      expect(api.accessToken, isNull);
      expect(api.refreshToken, isNull);
      expect(auth.user, isNull);
      expect(auth.isLoggedIn, isFalse);
    });

    test('bootstrap clears cached banned user on 403 ACCOUNT_BANNED', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dnk.access_token': 'acc-tok-banned',
        'dnk.refresh_token': 'ref-tok-banned',
        'dnk.user_json': jsonEncode({
          'id': 'u-banned',
          'displayName': 'BannedUser',
          'role': 'user',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/auth/me') {
          return http.Response(
            '{"error":{"code":"ACCOUNT_BANNED","message":"Banned","details":{"reason":"Spam"}}}',
            403,
          );
        }
        if (req.url.path == '/api/v1/time') {
          return http.Response('{"serverTimeMs":1700000000000}', 200);
        }
        return http.Response('{}', 200);
      });
      final clock = ClockSync();
      final api = ApiClient(
        baseUrl: 'https://dnk.test',
        store: store,
        clock: clock,
        httpClient: client,
      );
      final socket = SocketClient(clock: clock);
      final settings = AppSettings(store);
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);

      await auth.bootstrap();

      expect(auth.user, isNull);
      expect(api.hasSession, isFalse);
      expect(store.accessToken, isNull);
      expect(store.refreshToken, isNull);
    });

    test('LocalStore.deviceId uses 128-bit cryptographic random hex (not timestamp)', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefsA = await SharedPreferences.getInstance();
      final idA = LocalStore(prefsA).deviceId;
      expect(idA, matches(RegExp(r'^dev-[0-9a-f]{32}$')));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefsB = await SharedPreferences.getInstance();
      final idB = LocalStore(prefsB).deviceId;
      expect(idB, matches(RegExp(r'^dev-[0-9a-f]{32}$')));
      expect(idA, isNot(idB));
    });

    test('explicit loginWithPassword resets an open circuit breaker instead of throwing CircuitOpenException', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final clock = ClockSync();
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/config') {
          return http.Response('{"error":{"code":"INTERNAL","message":"down"}}', 503);
        }
        if (req.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'accessToken': 'acc-tok',
              'refreshToken': 'ref-tok',
              'user': {'id': 'u1', 'username': 'testqua', 'displayName': 'Test Qua'},
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });
      final api = ApiClient(
        baseUrl: 'https://dnk.test',
        store: store,
        clock: clock,
        httpClient: client,
      );

      // Trip the circuit breaker with repeated 503s on boot calls.
      for (var i = 0; i < 6; i++) {
        try {
          await api.appConfig();
        } catch (_) {}
      }

      // Subsequent non-auth call should fail fast with SERVICE_UNAVAILABLE (open breaker).
      await expectLater(
        () => api.disclaimer(),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'SERVICE_UNAVAILABLE')),
      );

      // Explicit user login resets the breaker and reaches /api/v1/auth/login.
      final res = await api.loginWithPassword(identifier: 'testqua', password: 'secret');
      expect(res.user.username, 'testqua');
      expect(res.accessToken, 'acc-tok');
    });
  });
}
