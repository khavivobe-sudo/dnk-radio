import 'dart:async';
import 'dart:js_interop';

import 'turnstile_bridge.dart';

@JS('window.__dnkWebBridge')
external _TurnstileJsBridge? get _jsBridge;

@JS('window.addEventListener')
external void _windowAddEventListener(String type, JSFunction listener);

extension type _TurnstileJsBridge(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> renderTurnstile(String siteKey, String action);
  external String getTurnstileToken();
  external void resetTurnstile();
  external void destroyTurnstile();
}

extension type _TurnstileEvent(JSObject _) implements JSObject {
  external _TurnstileEventDetail? get detail;
}

extension type _TurnstileEventDetail(JSObject _) implements JSObject {
  external JSString? get token;
  external JSString? get status;
}

final StreamController<TurnstileState> _ctrl =
    StreamController<TurnstileState>.broadcast();
bool _wired = false;

void _ensureWired() {
  if (_wired) return;
  _wired = true;
  try {
    _windowAddEventListener(
      'dnk:turnstile-state',
      ((JSAny? ev) {
        try {
          if (ev == null) return;
          final detail = (ev as _TurnstileEvent).detail;
          _ctrl.add(
            TurnstileState(
              token: detail?.token?.toDart ?? '',
              status: detail?.status?.toDart ?? 'idle',
            ),
          );
        } catch (_) {}
      }).toJS,
    );
  } catch (_) {}
}

bool get supportsInteractiveChallenge => false;

Stream<TurnstileState> get stateStream {
  _ensureWired();
  return _ctrl.stream;
}

String get currentToken {
  try {
    return _jsBridge?.getTurnstileToken() ?? '';
  } catch (_) {
    return '';
  }
}

Future<bool> render({required String siteKey, required String action}) async {
  _ensureWired();
  try {
    final bridge = _jsBridge;
    if (bridge == null) return false;
    final ok = await bridge.renderTurnstile(siteKey, action).toDart;
    return ok.toDart;
  } catch (_) {
    return false;
  }
}

Future<String> requestInteractiveToken({
  required String siteKey,
  required String action,
  required String baseUrl,
}) async =>
    currentToken;

void reset() {
  try {
    _jsBridge?.resetTurnstile();
  } catch (_) {}
}

void destroy() {
  try {
    _jsBridge?.destroyTurnstile();
  } catch (_) {}
}
