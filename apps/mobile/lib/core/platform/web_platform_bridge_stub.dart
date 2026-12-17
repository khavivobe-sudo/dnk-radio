import 'dart:async';
import 'dart:typed_data';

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

Future<bool> recoverFromStaleBundle({bool force = false}) async => false;

Future<bool> unlockLiveKitAudio() async => true;

bool setLiveKitAudioOutput(
  String cid, {
  required double volume,
  required bool muted,
}) =>
    false;

Future<({Uint8List bytes, String mimeType, String name})?> pickImageBytes({
  String accept = 'image/*',
  int maxDimension = 1600,
  double quality = 0.88,
}) async =>
    null;

Future<List<({Uint8List bytes, String mimeType, String name})>> pickMultiImageBytes({
  String accept = 'image/*',
  int maxDimension = 1600,
  double quality = 0.88,
  int maxCount = 9,
}) async =>
    const [];

Future<({Uint8List bytes, String mimeType})?> normalizeImageForUpload(
  Uint8List bytes, {
  String mimeType = 'image/jpeg',
  int maxDimension = 1600,
  double quality = 0.86,
  bool forceJpeg = false,
}) async =>
    null;
