import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'turnstile_bridge.dart';

const MethodChannel _channel = MethodChannel('app.dnkradio/turnstile');
final RegExp _siteKeyRe = RegExp(r'^[0-9a-zA-Z_-]{8,128}$');
final RegExp _actionRe = RegExp(r'^[a-z0-9_-]{2,32}$');

final StreamController<TurnstileState> _ctrl =
    StreamController<TurnstileState>.broadcast();
String _lastToken = '';

bool get supportsInteractiveChallenge =>
    defaultTargetPlatform == TargetPlatform.android;

Stream<TurnstileState> get stateStream => _ctrl.stream;

String get currentToken => _lastToken;

Future<bool> render({required String siteKey, required String action}) async =>
    false;

Future<String> requestInteractiveToken({
  required String siteKey,
  required String action,
  required String baseUrl,
}) async {
  final cleanKey = siteKey.trim();
  final cleanAction = _actionRe.hasMatch(action.trim().toLowerCase())
      ? action.trim().toLowerCase()
      : 'login';
  if (!_siteKeyRe.hasMatch(cleanKey) || !supportsInteractiveChallenge) {
    return '';
  }
  _lastToken = '';
  _ctrl.add(const TurnstileState(token: '', status: 'loading'));
  try {
    final token = await _channel
        .invokeMethod<String>('requestToken', <String, String>{
          'siteKey': cleanKey,
          'action': cleanAction,
          'baseUrl': baseUrl.trim(),
        })
        .timeout(const Duration(seconds: 65));
    final cleanToken = (token ?? '').trim();
    _lastToken = cleanToken;
    _ctrl.add(
      TurnstileState(
        token: cleanToken,
        status: cleanToken.isNotEmpty ? 'verified' : 'cancelled',
      ),
    );
    return cleanToken;
  } on MissingPluginException {
    _ctrl.add(const TurnstileState(token: '', status: 'error'));
    return '';
  } on PlatformException {
    _ctrl.add(const TurnstileState(token: '', status: 'error'));
    return '';
  } on TimeoutException {
    _ctrl.add(const TurnstileState(token: '', status: 'expired'));
    return '';
  }
}

void reset() {
  _lastToken = '';
  _ctrl.add(const TurnstileState(token: '', status: 'reset'));
}

void destroy() {
  _lastToken = '';
  if (supportsInteractiveChallenge) {
    unawaited(
      _channel.invokeMethod<bool>('dismiss').catchError((_) => false),
    );
  }
  _ctrl.add(const TurnstileState(token: '', status: 'destroyed'));
}
