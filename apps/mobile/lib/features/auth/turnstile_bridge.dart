import 'dart:async';

import 'turnstile_bridge_stub.dart'
    if (dart.library.js_interop) 'turnstile_bridge_web.dart'
    if (dart.library.io) 'turnstile_bridge_io.dart' as impl;

/// Snapshot of the Cloudflare Turnstile challenge state.
class TurnstileState {
  const TurnstileState({required this.token, required this.status});

  final String token;
  final String status;

  bool get hasToken => token.isNotEmpty;
}

/// Conditional bridge to Cloudflare Turnstile:
/// - On Web (`dart.library.js_interop`): renders the floating widget in `web-platform.js`.
/// - On Android (`dart.library.io`): invokes native `app.dnkradio/turnstile` WebView dialog.
/// - On unsupported targets / stubs: resolves cleanly to no-ops.
abstract final class TurnstileBridge {
  static bool get supportsInteractiveChallenge =>
      impl.supportsInteractiveChallenge;

  static Stream<TurnstileState> get stateStream => impl.stateStream;

  static String get currentToken => impl.currentToken;

  static Future<bool> render({
    required String siteKey,
    required String action,
  }) =>
      impl.render(siteKey: siteKey, action: action);

  static Future<String> requestInteractiveToken({
    required String siteKey,
    required String action,
    required String baseUrl,
  }) =>
      impl.requestInteractiveToken(
        siteKey: siteKey,
        action: action,
        baseUrl: baseUrl,
      );

  static void reset() => impl.reset();

  static void destroy() => impl.destroy();
}
