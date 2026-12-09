import 'dart:async';

import 'turnstile_bridge_stub.dart'
    if (dart.library.js_interop) 'turnstile_bridge_web.dart' as impl;

/// Snapshot of the Cloudflare Turnstile browser widget state.
class TurnstileState {
  const TurnstileState({required this.token, required this.status});

  final String token;
  final String status;

  bool get hasToken => token.isNotEmpty;
}

/// Conditional bridge to the lazy Cloudflare Turnstile widget hosted inside
/// `web-platform.js` (`window.__dnkWebBridge`).
///
/// On native Android/iOS and VM tests, all operations resolve cleanly to no-ops
/// with zero external scripts or network calls.
abstract final class TurnstileBridge {
  static Stream<TurnstileState> get stateStream => impl.stateStream;

  static String get currentToken => impl.currentToken;

  static Future<bool> render({
    required String siteKey,
    required String action,
  }) =>
      impl.render(siteKey: siteKey, action: action);

  static void reset() => impl.reset();

  static void destroy() => impl.destroy();
}
