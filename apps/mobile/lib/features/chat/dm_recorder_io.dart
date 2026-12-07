import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

import 'dm_recorder_types.dart';

/// Native voice recorder with two-tier reliability:
///  1. Primary: Dedicated OS `MethodChannel('app.dnkradio/voice_recorder')`
///     (Android `android.media.MediaRecorder` / iOS `AVAudioRecorder`), which
///     captures clean MPEG4-AAC audio whether or not a WebRTC room mic stream
///     is active and guarantees full file flush before `stop()` returns.
///  2. Fallback: `flutter_webrtc` `MediaRecorder` backed by a temporary
///     `getUserMedia({audio: true})` capture stream (required by Android
///     `AudioSamplesInterceptor` so non-seated listeners & DM users capture
///     real samples instead of 0-byte silent files), with bounded stop timeout.
class _NativeVoiceRecorder implements VoiceRecorder {
  static const MethodChannel _channel = MethodChannel(
    'app.dnkradio/voice_recorder',
  );

  bool _usingChannel = false;
  MediaRecorder? _webrtcRecorder;
  MediaStream? _tempMicStream;
  String? _path;
  bool _active = false;

  @override
  Future<void> start() async {
    if (_active) {
      await cancel();
    }
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/dnk_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    _path = path;
    _active = true;

    // Tier 1: Direct OS native recorder bridge (Android / iOS).
    try {
      await _channel.invokeMethod<bool>('start', <String, dynamic>{
        'path': path,
      });
      _usingChannel = true;
      return;
    } on MissingPluginException {
      // Desktop / test environment without native Activity bridge -> Tier 2.
      _usingChannel = false;
    } on PlatformException {
      // If hardware MediaRecorder was busy (e.g. strict OEM VoIP exclusive mic
      // during active WebRTC seat), fall back to WebRTC input interceptor.
      _usingChannel = false;
    }

    // Tier 2: WebRTC MediaRecorder with explicit microphone capture stream.
    MediaStream? stream;
    try {
      stream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': true,
        'video': false,
      });
      final recorder = MediaRecorder(albumName: 'DNKRadio');
      await recorder.start(path, audioChannel: RecorderAudioChannel.INPUT);
      _tempMicStream = stream;
      _webrtcRecorder = recorder;
    } catch (_) {
      await _disposeStream(stream);
      _active = false;
      _usingChannel = false;
      _webrtcRecorder = null;
      _tempMicStream = null;
      _path = null;
      rethrow;
    }
  }

  @override
  Future<VoiceClip?> stop() async {
    final usedChannel = _usingChannel;
    final webrtcRec = _webrtcRecorder;
    final stream = _tempMicStream;
    var path = _path;

    _active = false;
    _usingChannel = false;
    _webrtcRecorder = null;
    _tempMicStream = null;
    _path = null;

    if (usedChannel) {
      try {
        final returnedPath = await _channel
            .invokeMethod<String?>('stop')
            .timeout(const Duration(seconds: 3));
        if (returnedPath != null && returnedPath.isNotEmpty) {
          path = returnedPath;
        } else {
          // Native recorder confirmed clip was too short or empty.
          await _deleteFile(path);
          return null;
        }
      } catch (_) {
        await _deleteFile(path);
        return null;
      }
    } else {
      if (webrtcRec != null) {
        try {
          await webrtcRec.stop().timeout(const Duration(seconds: 2));
        } catch (_) {
          // Already stopped or timed out.
        }
      }
      await _disposeStream(stream);
      // Allow WebRTC's AudioFileRenderer.release() thread to flush moov atom.
      await Future<void>.delayed(const Duration(milliseconds: 140));
    }

    if (path == null) return null;
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
    if (!await file.exists()) return null;
    final Uint8List bytes = await file.readAsBytes();
    await _deleteFile(path);
    if (bytes.isEmpty) return null;
    return VoiceClip(bytes: bytes, mimeType: 'audio/mp4');
  }

  @override
  Future<void> cancel() async {
    final usedChannel = _usingChannel;
    final webrtcRec = _webrtcRecorder;
    final stream = _tempMicStream;
    final path = _path;

    _active = false;
    _usingChannel = false;
    _webrtcRecorder = null;
    _tempMicStream = null;
    _path = null;

    if (usedChannel) {
      try {
        await _channel.invokeMethod<void>('cancel').timeout(
          const Duration(seconds: 2),
        );
      } catch (_) {}
    } else {
      if (webrtcRec != null) {
        try {
          await webrtcRec.stop().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      await _disposeStream(stream);
    }
    await _deleteFile(path);
  }

  Future<void> _disposeStream(MediaStream? stream) async {
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  Future<void> _deleteFile(String? path) async {
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

VoiceRecorder createVoiceRecorder() => _NativeVoiceRecorder();
