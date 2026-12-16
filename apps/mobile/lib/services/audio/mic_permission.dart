import 'mic_permission_stub.dart'
    if (dart.library.io) 'mic_permission_io.dart'
    if (dart.library.js_interop) 'mic_permission_web.dart'
    as impl;

enum MicPermissionResult {
  granted,
  denied,
  permanentlyDenied,
  unsupported,
}

/// Platform-aware microphone permission preflight before requesting/taking a mic seat.
abstract final class MicPermission {
  static Future<MicPermissionResult> warmUp() => impl.warmUp();
  static Future<MicPermissionResult> checkStatus() => impl.checkStatus();
}
