/// Hold-to-record bridge: native recorder where `dart:io` exists, stub on web.
library;

import 'dm_recorder_stub.dart'
    if (dart.library.io) 'dm_recorder_io.dart'
    as impl;
import 'dm_recorder_types.dart';

export 'dm_recorder_types.dart';

VoiceRecorder createVoiceRecorder() => impl.createVoiceRecorder();
