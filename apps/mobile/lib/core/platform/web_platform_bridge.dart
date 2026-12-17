import 'dart:async';
import 'dart:typed_data';

import 'web_platform_bridge_stub.dart'
    if (dart.library.js_interop) 'web_platform_bridge_web.dart' as impl;

typedef PickedImageData = ({Uint8List bytes, String mimeType, String name});

/// Safe, zero-dependency bridge to DNK Radio's same-origin `web-platform.js`
/// runtime helpers (MediaSession API, dynamic document title & theme-color,
/// PWA install prompt, fullscreen toggle, clipboard copy, `?room=` deep link).
///
/// On native Android/iOS/desktop and VM tests, all calls resolve to safe no-ops.
abstract final class WebPlatformBridge {
  static Stream<String> get mediaActions => impl.mediaActions;
  static Stream<bool> get pwaAvailableStream => impl.pwaAvailableStream;
  static Stream<bool> get fullscreenStream => impl.fullscreenStream;

  static bool get canInstallPwa => impl.canInstallPwa;
  static bool get isFullscreen => impl.isFullscreen;
  static bool get isStandalone => impl.isStandalone;
  static String get pageOrigin => impl.pageOrigin;

  static void setDocumentMeta({required String title, String? themeColorHex}) =>
      impl.setDocumentMeta(title: title, themeColorHex: themeColorHex);

  static void setMediaSession({
    required String title,
    required String artist,
    required String album,
    String? artworkUrl,
    required bool isPlaying,
  }) =>
      impl.setMediaSession(
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        isPlaying: isPlaying,
      );

  static void clearMediaSession() => impl.clearMediaSession();

  static Future<String> promptInstallPwa() => impl.promptInstallPwa();

  static bool toggleFullscreen() => impl.toggleFullscreen();

  static bool copyText(String text) => impl.copyText(text);

  static String? consumeInitialRoomId() => impl.consumeInitialRoomId();

  static bool openTrustedExternal(String url) => impl.openTrustedExternal(url);

  static void reloadPage() => impl.reloadPage();

  /// Unregisters stale Service Workers, purges old Flutter caches, and reloads
  /// with a cache-busting query parameter while preserving `#/...` hash routes.
  /// Returns `false` if automatic recovery already ran recently (preventing loops).
  static Future<bool> recoverFromStaleBundle({bool force = false}) =>
      impl.recoverFromStaleBundle(force: force);

  /// Plays all active LiveKit `<audio>` elements on Web after a user gesture.
  /// Returns `true` when playback is unlocked (no `NotAllowedError`).
  static Future<bool> unlockLiveKitAudio() => impl.unlockLiveKitAudio();

  /// Sets volume (`0..1`) and mute flag on a Web LiveKit `<audio>` element.
  static bool setLiveKitAudioOutput(
    String cid, {
    required double volume,
    required bool muted,
  }) =>
      impl.setLiveKitAudioOutput(cid, volume: volume, muted: muted);

  /// Picks one image via a native `<input type="file">` reading `arrayBuffer()`
  /// synchronously inside `onchange` (no `blob:` URLs) on Web.
  static Future<PickedImageData?> pickImageBytes({
    String accept = 'image/*',
    int maxDimension = 1600,
    double quality = 0.88,
  }) =>
      impl.pickImageBytes(
        accept: accept,
        maxDimension: maxDimension,
        quality: quality,
      );

  /// Picks multiple images via `<input type="file" multiple>` reading
  /// `arrayBuffer()` directly on Web.
  static Future<List<PickedImageData>> pickMultiImageBytes({
    String accept = 'image/*',
    int maxDimension = 1600,
    double quality = 0.88,
    int maxCount = 9,
  }) =>
      impl.pickMultiImageBytes(
        accept: accept,
        maxDimension: maxDimension,
        quality: quality,
        maxCount: maxCount,
      );

  /// On Web, downscales and normalizes browser-picked photos (including large
  /// camera shots, HEIC on Safari, AVIF, BMP, PNG) into crisp upload-safe JPEG
  /// bytes via HTML5 Canvas. Returns `null` on native platforms or if unchanged.
  static Future<({Uint8List bytes, String mimeType})?> normalizeImageForUpload(
    Uint8List bytes, {
    String mimeType = 'image/jpeg',
    int maxDimension = 1600,
    double quality = 0.86,
    bool forceJpeg = false,
  }) =>
      impl.normalizeImageForUpload(
        bytes,
        mimeType: mimeType,
        maxDimension: maxDimension,
        quality: quality,
        forceJpeg: forceJpeg,
      );
}
