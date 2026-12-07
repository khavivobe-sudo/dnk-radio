/// Hold-to-record bridge: native Android/iOS recorder (with WebRTC fallback)
/// where `dart:io` exists, stub on unsupported platforms.
library;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import 'dm_recorder_stub.dart'
    if (dart.library.io) 'dm_recorder_io.dart'
    as impl;
import 'dm_recorder_types.dart';

export 'dm_recorder_types.dart';

@visibleForTesting
VoiceRecorder Function()? voiceRecorderFactoryOverride;

/// True when the active platform supports native voice recording (or a test
/// override is installed).
bool get isVoiceRecordingSupported => !kIsWeb || voiceRecorderFactoryOverride != null;

/// True when a test recorder override is active (used to bypass OS permission prompts in unit tests).
bool get hasVoiceRecorderOverride => voiceRecorderFactoryOverride != null;

VoiceRecorder createVoiceRecorder() {
  final override = voiceRecorderFactoryOverride;
  if (override != null) return override();
  return impl.createVoiceRecorder();
}
