import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

import 'dm_recorder_types.dart';

/// Native hold-to-record using the `flutter_webrtc` MediaRecorder (already a
/// dependency): Android records the mic (`RecorderAudioChannel.INPUT`) into a
/// temporary `.m4a` (AAC/MPEG-4) file; iOS uses the same plugin API.
class _NativeVoiceRecorder implements VoiceRecorder {
  final MediaRecorder _recorder = MediaRecorder(albumName: 'DNKRadio');
  String? _path;

  @override
  Future<void> start() async {
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/dnk_dm_${DateTime.now().millisecondsSinceEpoch}.m4a';
    _path = path;
    await _recorder.start(path, audioChannel: RecorderAudioChannel.INPUT);
  }

  @override
  Future<VoiceClip?> stop() async {
    final path = _path;
    _path = null;
    try {
      await _recorder.stop();
    } catch (_) {
      // already stopped / not started
    }
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final Uint8List bytes = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}
    if (bytes.isEmpty) return null;
    return VoiceClip(bytes: bytes, mimeType: 'audio/mp4');
  }

  @override
  Future<void> cancel() async {
    final path = _path;
    _path = null;
    try {
      await _recorder.stop();
    } catch (_) {}
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}

VoiceRecorder createVoiceRecorder() => _NativeVoiceRecorder();
