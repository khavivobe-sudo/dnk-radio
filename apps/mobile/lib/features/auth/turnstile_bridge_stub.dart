import 'dart:async';

import 'turnstile_bridge.dart';

bool get supportsInteractiveChallenge => false;

Stream<TurnstileState> get stateStream => const Stream<TurnstileState>.empty();

String get currentToken => '';

Future<bool> render({required String siteKey, required String action}) async =>
    false;

Future<String> requestInteractiveToken({
  required String siteKey,
  required String action,
  required String baseUrl,
}) async =>
    '';

void reset() {}

void destroy() {}
