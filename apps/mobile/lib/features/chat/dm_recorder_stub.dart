import 'dm_recorder_types.dart';

/// Web / unsupported-platform stub: recording is a no-op that reports
/// unsupported so the UI can explain it gently (playback still works on web).
class _UnsupportedRecorder implements VoiceRecorder {
  @override
  Future<void> start() async {
    throw UnsupportedError('Ghi âm chưa hỗ trợ trên nền tảng này');
  }

  @override
  Future<VoiceClip?> stop() async => null;

  @override
  Future<void> cancel() async {}
}

VoiceRecorder createVoiceRecorder() => _UnsupportedRecorder();
