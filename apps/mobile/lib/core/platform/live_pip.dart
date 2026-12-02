import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Picture-in-picture bridge for the live room (Android only).
///
/// The listener who leaves the app mid-stream should keep *seeing* the room, not
/// just hearing it — that is what PiP is for. Android gives it to us almost for
/// free: the activity declares `supportsPictureInPicture`, and
/// [MainActivity] exposes three calls on [LivePip.channel].
///
/// iOS deliberately has **no** implementation here. `AVPictureInPictureController`
/// only mirrors *video* (`AVPlayerLayer` or an `AVSampleBufferDisplayLayer`); a
/// live room that is audio plus Flutter-drawn UI has no layer for it to mirror.
/// Faking it with a generated video would cost battery for a worse result, so the
/// `.isAndroid` guards below simply return false there and the app falls back to
/// the in-app mini-player, which already works.
///
/// Nothing here throws: PiP is a nicety, and a device or OEM that refuses it must
/// never break the room.
class LivePip {
  LivePip._();

  static final LivePip instance = LivePip._();

  static const MethodChannel channel = MethodChannel('app.dnkradio/live_pip');

  bool _hooked = false;
  bool? _supported;

  /// True while the activity is currently in its small floating window. The live
  /// room reads this to swap to a compact layout (big controls, no chat).
  final ValueNotifier<bool> inPip = ValueNotifier<bool>(false);

  Future<bool> get supported async {
    final cached = _supported;
    if (cached != null) return cached;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return _supported = false;
    _hook();
    try {
      _supported = await channel.invokeMethod<bool>('isSupported') ?? false;
    } on PlatformException {
      _supported = false;
    } on MissingPluginException {
      _supported = false;
    }
    return _supported!;
  }

  void _hook() {
    if (_hooked) return;
    _hooked = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged') {
        inPip.value = call.arguments == true;
      }
    });
  }

  /// Asks Android to shrink the activity right now (a "thu nhỏ" button).
  ///
  /// [width]/[height] are the window's aspect ratio — the live room passes its
  /// own size so the floating window is shaped like the screen, not a fixed guess.
  Future<bool> enter({required int width, required int height}) async {
    if (!await supported) return false;
    try {
      return await channel.invokeMethod<bool>('enter', <String, Object?>{
            'width': width,
            'height': height,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Arms (or disarms) automatic entry.
  ///
  /// On Android 12+ this is what makes a home swipe slide the room into PiP with
  /// no transition at all — the ideal behaviour and the one users are used to
  /// from video apps. Called on entering/leaving the live screen.
  Future<void> arm({required bool enabled, int width = 9, int height = 16}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _hook();
    try {
      await channel.invokeMethod<void>('arm', <String, Object?>{
        'enabled': enabled,
        'width': width,
        'height': height,
      });
    } on PlatformException {
      // OEM refuses the params — the explicit "thu nhỏ" button still works.
    } on MissingPluginException {
      // Not the Android host (tests, desktop shell).
    }
  }
}
