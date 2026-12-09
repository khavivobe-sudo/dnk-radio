import 'dart:async';

import 'turnstile_bridge.dart';

Stream<TurnstileState> get stateStream => const Stream<TurnstileState>.empty();

String get currentToken => '';

Future<bool> render({required String siteKey, required String action}) async =>
    false;

void reset() {}

void destroy() {}
