import 'dart:js_interop';

// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

import 'mic_permission.dart';

Future<MicPermissionResult> checkStatus() async {
  try {
    final perms = web.window.navigator.permissions;
    final desc = <String, Object?>{'name': 'microphone'}.jsify();
    if (desc != null) {
      final status = await perms.query(desc as JSObject).toDart;
      final state = status.state.toLowerCase();
      if (state == 'granted') return MicPermissionResult.granted;
      if (state == 'denied') return MicPermissionResult.permanentlyDenied;
      return MicPermissionResult.denied;
    }
  } catch (_) {
    // Safari / Firefox older versions may omit Permissions.query('microphone').
  }
  return MicPermissionResult.denied;
}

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
      final actual = await checkStatus();
      return actual == MicPermissionResult.permanentlyDenied
          ? MicPermissionResult.permanentlyDenied
          : MicPermissionResult.denied;
    }
    return MicPermissionResult.denied;
  }
}
