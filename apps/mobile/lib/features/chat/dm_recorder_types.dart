import 'dart:typed_data';

/// A recorded voice clip ready to be uploaded through `/api/v1/media`.
class VoiceClip {
  const VoiceClip({
    required this.bytes,
    required this.mimeType,
    this.durationMs = 0,
  });

  final Uint8List bytes;
  final String mimeType;
  final int durationMs;
}

/// Hold-to-record engine used by the DM composer.
///
/// Implemented with the already-bundled `flutter_webrtc` native recorder on
/// Android/iOS; on Flutter Web (and any unsupported platform) [start] throws an
/// [UnsupportedError] and the composer shows a friendly notice instead.
abstract class VoiceRecorder {
  Future<void> start();
  Future<VoiceClip?> stop();
  Future<void> cancel();
}
