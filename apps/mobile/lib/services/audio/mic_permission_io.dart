import 'package:permission_handler/permission_handler.dart';

import 'mic_permission.dart';

Future<MicPermissionResult> checkStatus() async {
  try {
    final status = await Permission.microphone.status;
    if (status.isGranted || status.isLimited) {
      return MicPermissionResult.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicPermissionResult.permanentlyDenied;
    }
    return MicPermissionResult.denied;
  } catch (_) {
    return MicPermissionResult.granted;
  }
}

Future<MicPermissionResult> warmUp() async {
  try {
    var status = await Permission.microphone.status;
    if (status.isGranted || status.isLimited) {
      return MicPermissionResult.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicPermissionResult.permanentlyDenied;
    }
    status = await Permission.microphone.request();
    if (status.isGranted || status.isLimited) {
      return MicPermissionResult.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicPermissionResult.permanentlyDenied;
    }
    return MicPermissionResult.denied;
  } catch (_) {
    // Desktop / widget-test hosts without permission_handler: let WebRTC try.
    return MicPermissionResult.granted;
  }
}
