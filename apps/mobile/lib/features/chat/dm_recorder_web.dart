import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

import 'dm_recorder_types.dart';

/// Browser MediaRecorder implementation (Chrome, Edge, Firefox & iOS Safari 14.5+).
///
/// Prefers `audio/mp4` first (supported natively on iPhone/iPad Safari and cleanly
/// playable on Android/iOS/Desktop), then falls back to `audio/webm;codecs=opus`
/// and `audio/webm`.
class _WebVoiceRecorder implements VoiceRecorder {
  web.MediaStream? _stream;
  web.MediaRecorder? _recorder;
  final List<web.Blob> _chunks = <web.Blob>[];
  String _selectedMime = '';
  DateTime? _startedAt;
  Completer<void>? _stopCompleter;

  static String _pickSupportedMime() {
    for (final candidate in const <String>[
      'audio/mp4',
      'audio/mp4;codecs=mp4a.40.2',
      'audio/webm;codecs=opus',
      'audio/webm',
      'audio/ogg;codecs=opus',
    ]) {
      try {
        if (web.MediaRecorder.isTypeSupported(candidate)) {
          return candidate;
        }
      } catch (_) {}
    }
    return '';
  }

  static String _normalizeMime(String raw) {
    final base = raw.split(';').first.trim().toLowerCase();
    if (base == 'audio/mp4' ||
        base == 'audio/webm' ||
        base == 'audio/ogg' ||
        base == 'audio/mpeg' ||
        base == 'audio/wav') {
      return base;
    }
    if (base == 'video/webm') return 'audio/webm';
    if (base == 'video/mp4') return 'audio/mp4';
    return 'audio/mp4';
  }

  void _releaseStream() {
    final stream = _stream;
    _stream = null;
    if (stream == null) return;
    try {
      final tracks = stream.getTracks().toDart;
      for (final track in tracks) {
        track.stop();
      }
    } catch (_) {}
  }

  @override
  Future<void> start() async {
    if (_recorder != null) {
      await cancel();
    }
    _chunks.clear();
    _stopCompleter = null;

    final constraints = web.MediaStreamConstraints(audio: true.toJS, video: false.toJS);
    final stream = await web.window.navigator.mediaDevices.getUserMedia(constraints).toDart;
    _stream = stream;

    final mime = _pickSupportedMime();
    _selectedMime = mime;

    late final web.MediaRecorder recorder;
    try {
      recorder = mime.isNotEmpty
          ? web.MediaRecorder(
              stream,
              web.MediaRecorderOptions(mimeType: mime, audioBitsPerSecond: 64000),
            )
          : web.MediaRecorder(
              stream,
              web.MediaRecorderOptions(audioBitsPerSecond: 64000),
            );
    } catch (_) {
      recorder = mime.isNotEmpty
          ? web.MediaRecorder(stream, web.MediaRecorderOptions(mimeType: mime))
          : web.MediaRecorder(stream);
    }
    _recorder = recorder;

    recorder.ondataavailable = ((web.BlobEvent event) {
      if (event.data.size > 0) {
        _chunks.add(event.data);
      }
    }).toJS;

    recorder.onstop = ((web.Event _) {
      final c = _stopCompleter;
      if (c != null && !c.isCompleted) c.complete();
    }).toJS;

    recorder.onerror = ((web.Event _) {
      final c = _stopCompleter;
      if (c != null && !c.isCompleted) c.complete();
    }).toJS;

    _startedAt = DateTime.now();
    // Timeslice keeps chunks flowing smoothly on iOS Safari & mobile Chrome.
    recorder.start(250);
  }

  @override
  Future<VoiceClip?> stop() async {
    final recorder = _recorder;
    final startedAt = _startedAt;
    _recorder = null;
    _startedAt = null;

    if (recorder == null) {
      _releaseStream();
      return null;
    }

    final completer = Completer<void>();
    _stopCompleter = completer;
    try {
      if (recorder.state != 'inactive') {
        recorder.stop();
        await completer.future.timeout(
          const Duration(seconds: 3),
          onTimeout: () {},
        );
      }
    } catch (_) {}

    final mimeUsed = recorder.mimeType.isNotEmpty ? recorder.mimeType : _selectedMime;
    _releaseStream();

    if (_chunks.isEmpty) return null;

    final jsArray = _chunks.toJS;
    _chunks.clear();
    final combined = mimeUsed.isNotEmpty
        ? web.Blob(jsArray, web.BlobPropertyBag(type: mimeUsed))
        : web.Blob(jsArray);

    if (combined.size <= 0) return null;
    final buf = await combined.arrayBuffer().toDart;
    final bytes = Uint8List.view(buf.toDart);
    if (bytes.isEmpty) return null;

    final durMs = startedAt == null ? 0 : DateTime.now().difference(startedAt).inMilliseconds;
    return VoiceClip(
      bytes: bytes,
      mimeType: _normalizeMime(mimeUsed),
      durationMs: durMs,
    );
  }

  @override
  Future<void> cancel() async {
    final recorder = _recorder;
    _recorder = null;
    _startedAt = null;
    try {
      if (recorder != null && recorder.state != 'inactive') {
        recorder.stop();
      }
    } catch (_) {}
    _chunks.clear();
    _releaseStream();
  }
}

VoiceRecorder createVoiceRecorder() => _WebVoiceRecorder();
