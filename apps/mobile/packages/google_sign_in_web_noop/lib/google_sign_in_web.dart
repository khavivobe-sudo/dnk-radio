import 'dart:async';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

/// Zero-network web implementation of [GoogleSignInPlatform].
///
/// The upstream `google_sign_in_web` package eagerly appends
/// `<script src="https://accounts.google.com/gsi/client">` during plugin
/// registration at app boot — even when Google Sign-In is never rendered on
/// web. Under DNK Radio's strict `script-src 'self' 'wasm-unsafe-eval'` CSP,
/// that unwanted script tag causes a CSP violation error on every page load.
///
/// Registering this CSP-safe stub keeps Android (`google_sign_in_android`) and
/// iOS (`google_sign_in_ios`) completely untouched while guaranteeing zero
/// third-party script injection on Web Studio.
class GoogleSignInPlugin extends GoogleSignInPlatform {
  GoogleSignInPlugin();

  /// Registers this zero-network stub as the active [GoogleSignInPlatform].
  static void registerWith(Registrar registrar) {
    GoogleSignInPlatform.instance = GoogleSignInPlugin();
  }

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) =>
      Future<AuthenticationResults?>.value(null);

  @override
  bool supportsAuthenticate() => false;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) {
    return Future<AuthenticationResults>.error(
      UnsupportedError('Google Sign-In is not enabled on DNK Radio Web Studio.'),
    );
  }

  @override
  bool authorizationRequiresUserInteraction() => true;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {}

  @override
  Future<void> signOut(SignOutParams params) async {}

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => null;
}
