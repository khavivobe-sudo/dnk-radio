import 'dart:js_interop';

// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

import 'mic_permission.dart';

Future<MicPermissionResult> warmUp() async {
  try {
    final constraints = web.MediaStreamConstraints(
      audio: true.toJS,
      video: false.toJS,
    );
    final stream = await web.window.navigator.mediaDevices
        .getUserMedia(constraints)
        .toDart;
    try {
      for (final track in stream.getTracks().toDart) {
        track.stop();
      }
    } catch (_) {}
    return MicPermissionResult.granted;
  } catch (e) {
    final msg = '$e'.toLowerCase();
    if (msg.contains('notfound') ||
        msg.contains('notsupported') ||
        msg.contains('mediadevices')) {
      return MicPermissionResult.unsupported;
    }
    if (msg.contains('notallowed') ||
        msg.contains('permission') ||
        msg.contains('denied')) {
      return MicPermissionResult.permanentlyDenied;
    }
    return MicPermissionResult.denied;
  }
}
