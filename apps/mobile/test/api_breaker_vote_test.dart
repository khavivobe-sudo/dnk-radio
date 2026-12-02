import 'dart:io';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_config.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The circuit breaker votes once per **logical request**, not once per retry.
///
/// This is a regression test for the banner that made the app unusable on both
/// Android and the laptop:
///
///   "Máy chủ đang tạm thời gián đoạn. Vui lòng thử lại sau ít giây."
///
/// The message only comes from an **open circuit**, so seeing it while the
/// server answers 200 everywhere means the circuit opened for the wrong reason.
/// It did: the retry loop used to call `breaker.allowsRequest` on every
/// iteration and report a failure for every failed *attempt*, so one request
/// with three attempts cast three votes. The two boot requests (`/config` from
/// the splash, `/health` from the connectivity probe) supplied six votes between
/// them — more than the threshold of five — and the circuit was already open
/// before the user typed a password.
///
/// A real local HTTP server is used rather than a fake: the thing under test is
/// the interaction between the retry loop and the breaker across real socket
/// round-trips, which a stub `http.Client` would let us get wrong in exactly the
/// same way the bug did.
void main() {
  late HttpServer server;
  late LocalStore store;
  var hits = 0;

  setUp(() async {
    hits = 0;
    ApiConfig.resetToDefaults();
    ApiConfig.maxAttempts = 3;
    ApiConfig.breakerThreshold = 5;

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      hits++;
      // Drain the body so the socket closes cleanly.
      await request.drain<void>();
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"error":{"code":"INTERNAL","message":"down"}}');
      await request.response.close();
    });

    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = LocalStore(await SharedPreferences.getInstance());
  });

  tearDown(() async {
    await server.close(force: true);
    ApiConfig.resetToDefaults();
  });

  ApiClient newClient() =>
      ApiClient(baseUrl: 'http://127.0.0.1:${server.port}', store: store);

  test('three retries of one request are one vote, not three', () async {
    final api = newClient();

    // Two logical requests that each burn their full retry budget.
    for (var i = 0; i < 2; i++) {
      await expectLater(
        api.appConfig(),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'INTERNAL'),
        ),
      );
    }
    expect(hits, 6, reason: 'two requests x three attempts really hit the wire');

    // 6 failed attempts, but only 2 votes: below the threshold of 5, so the
    // circuit must still be closed and this call must really reach the server.
    // Before the fix the breaker was already open here and answered instantly
    // with SERVICE_UNAVAILABLE without opening a socket.
    await expectLater(
      api.appConfig(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', isNot('SERVICE_UNAVAILABLE'))
            .having((e) => e.statusCode, 'statusCode', 503),
      ),
    );
    expect(hits, 9, reason: 'the circuit was still closed, so this reached the network');
  });

  test('the circuit still opens once real requests keep failing', () async {
    final api = newClient();

    // Five *logical* requests = five votes: the threshold is genuinely reached,
    // so the guard still works and is not simply disabled by the fix.
    for (var i = 0; i < 5; i++) {
      await expectLater(api.appConfig(), throwsA(isA<ApiException>()));
    }
    final before = hits;

    await expectLater(
      api.appConfig(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'SERVICE_UNAVAILABLE')
            .having((e) => e.message, 'message', contains('Máy chủ')),
      ),
    );
    expect(hits, before, reason: 'an open circuit must fail fast without a socket');
  });

  test('pointing the client at another server clears the breaker', () async {
    final api = newClient();

    // Open the circuit against the dead server.
    for (var i = 0; i < 5; i++) {
      await expectLater(api.appConfig(), throwsA(isA<ApiException>()));
    }
    await expectLater(
      api.appConfig(),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'SERVICE_UNAVAILABLE'),
      ),
    );

    // The user opens the server-settings sheet and points the app elsewhere.
    // That is the escape hatch when the app looks dead, so the new host must be
    // asked — an open circuit would refuse it without a single socket.
    final healthy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    healthy.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"minAppVersion":"5.1.1","gifts":[]}');
      await request.response.close();
    });
    addTearDown(() => healthy.close(force: true));

    api.baseUrl = 'http://127.0.0.1:${healthy.port}';
    final cfg = await api.appConfig();
    expect(cfg, isA<Map<String, dynamic>>());
  });

  test('a success resets the count, so a flaky boot does not accumulate', () async {
    final api = newClient();

    // 4 votes toward the threshold of 5...
    for (var i = 0; i < 4; i++) {
      await expectLater(api.appConfig(), throwsA(isA<ApiException>()));
    }

    // ...then the server answers once. `baseUrl` is mutable on purpose (the
    // server-settings sheet points a live client at a different host), so the
    // *same* breaker observes this success.
    final healthy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    healthy.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"minAppVersion":"5.1.1","gifts":[]}');
      await request.response.close();
    });
    addTearDown(() => healthy.close(force: true));

    api.baseUrl = 'http://127.0.0.1:${healthy.port}';
    await api.appConfig();
    api.baseUrl = 'http://127.0.0.1:${server.port}';

    // The counter is back at zero, so this request must reach the wire instead
    // of failing fast — otherwise a single good boot request left the app one
    // hiccup away from the banner.
    final before = hits;
    await expectLater(
      api.appConfig(),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', isNot('SERVICE_UNAVAILABLE')),
      ),
    );
    expect(hits, greaterThan(before), reason: 'the reset let the request through');
  });
}
