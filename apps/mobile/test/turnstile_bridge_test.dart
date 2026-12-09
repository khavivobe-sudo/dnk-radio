import 'dart:io';

import 'package:dnk_radio/features/auth/turnstile_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.dnkradio/turnstile');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TurnstileBridge.reset();
  });

  test('TurnstileBridge enables interactive challenge on Android and forwards valid args', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(TurnstileBridge.supportsInteractiveChallenge, isTrue);

    Map<Object?, Object?>? capturedArgs;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestToken') {
        capturedArgs = call.arguments as Map<Object?, Object?>;
        return 'real-android-cf-token-xyz';
      }
      return true;
    });

    final token = await TurnstileBridge.requestInteractiveToken(
      siteKey: '0x4AAAAAAGnaO2AjqL0GizQG',
      action: 'register',
      baseUrl: 'https://app.dunukha.store',
    );
    expect(token, equals('real-android-cf-token-xyz'));
    expect(TurnstileBridge.currentToken, equals('real-android-cf-token-xyz'));
    expect(capturedArgs?['siteKey'], equals('0x4AAAAAAGnaO2AjqL0GizQG'));
    expect(capturedArgs?['action'], equals('register'));
    expect(capturedArgs?['baseUrl'], equals('https://app.dunukha.store'));
  });

  test('TurnstileBridge rejects malformed siteKey without invoking native channel and handles cancellation/missing plugin', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var called = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      called = true;
      return '';
    });

    final bad = await TurnstileBridge.requestInteractiveToken(
      siteKey: "'; alert(1); //",
      action: 'login',
      baseUrl: 'https://app.dunukha.store',
    );
    expect(bad, isEmpty);
    expect(called, isFalse);

    // Valid siteKey with user cancel -> empty token
    final cancelled = await TurnstileBridge.requestInteractiveToken(
      siteKey: '0x4AAAAAAGnaO2AjqL0GizQG',
      action: 'login',
      baseUrl: 'https://app.dunukha.store',
    );
    expect(cancelled, isEmpty);
    expect(called, isTrue);

    // MissingPluginException resilience (e.g. VM/desktop host)
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    final missing = await TurnstileBridge.requestInteractiveToken(
      siteKey: '0x4AAAAAAGnaO2AjqL0GizQG',
      action: 'login',
      baseUrl: 'https://app.dunukha.store',
    );
    expect(missing, isEmpty);
  });

  test('Android MainActivity Turnstile WebView enforces strict allowlist and disables local file/content access', () {
    final mainActivity = File(
      'android/app/src/main/kotlin/app/dnkradio/dnk_radio/MainActivity.kt',
    ).readAsStringSync();
    expect(mainActivity, contains('app.dnkradio/turnstile'));
    expect(mainActivity, contains('allowFileAccess = false'));
    expect(mainActivity, contains('allowContentAccess = false'));
    expect(mainActivity, contains('javaScriptCanOpenWindowsAutomatically = false'));
    expect(mainActivity, contains('MIXED_CONTENT_NEVER_ALLOW'));
    expect(mainActivity, contains('challenges.cloudflare.com'));
    expect(mainActivity, contains('TRUSTED_TURNSTILE_HOSTS'));
    expect(mainActivity, contains('TurnstileJsInterface'));
    expect(mainActivity, contains('setAcceptThirdPartyCookies'));
    expect(mainActivity, contains('window?.setLayout'));
    expect(mainActivity, contains('onRenderProcessGone'));
    expect(mainActivity, contains('Thử lại'));

    final proguard = File('android/app/proguard-rules.pro').readAsStringSync();
    expect(proguard, contains('@android.webkit.JavascriptInterface'));
    expect(proguard, contains('TurnstileJsInterface'));
  });
}
