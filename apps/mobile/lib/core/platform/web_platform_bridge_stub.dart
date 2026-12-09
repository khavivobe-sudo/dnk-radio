import 'dart:async';

/// No-op native / VM test stub for [WebPlatformBridge].
Stream<String> get mediaActions => const Stream<String>.empty();
Stream<bool> get pwaAvailableStream => const Stream<bool>.empty();
Stream<bool> get fullscreenStream => const Stream<bool>.empty();

bool get canInstallPwa => false;
bool get isFullscreen => false;
bool get isStandalone => false;
String get pageOrigin => '';

void setDocumentMeta({required String title, String? themeColorHex}) {}

void setMediaSession({
  required String title,
  required String artist,
  required String album,
  String? artworkUrl,
  required bool isPlaying,
}) {}

void clearMediaSession() {}

Future<String> promptInstallPwa() async => 'unavailable';

bool toggleFullscreen() => false;

bool copyText(String text) => false;

String? consumeInitialRoomId() => null;

bool openTrustedExternal(String url) => false;

void reloadPage() {}
