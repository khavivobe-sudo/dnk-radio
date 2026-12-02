import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/gift/gift_safe_zone.dart'
    show GiftDegradationMode, detectDefaultDegradationMode, giftDegradationMode;
import '../config/app_config.dart';

/// Picks the gift-effect quality tier this device should default to.
///
/// The gift renderer is the app's single most expensive operation (a full-screen
/// H.264 decode plus a per-pixel alpha shader). On the low-end phones this app
/// now supports — Android 6, 1.5 GB RAM, a 2014 SoC — leaving that at `full`
/// makes the whole room stutter the first time somebody sends a gift.
///
/// There is no public Flutter API for "how fast is this device", so this uses the
/// two signals that are free and reliable:
///
///  * **Android SDK level**, read through the same `app.dnkradio/foreground_guard`
///    channel the audio layer already uses (`sdkInt`). API 23–25 is the 2015–16
///    band; those get `reduced` (vector scenes — visually very close, no video
///    decode at all).
///  * **Software rendering**, detectable from the renderer name. `swiftshader` /
///    `llvmpipe` means there is no usable GPU, so even vector scenes are painted
///    on the CPU — those drop to `staticFallback`.
///
/// The result is *only a default*. A user who opens the gift sheet and picks a
/// quality explicitly overwrites it, and this never runs again for that install.
class DeviceProfile {
  DeviceProfile._();

  static const MethodChannel _channel = MethodChannel('app.dnkradio/foreground_guard');

  /// Android API level, or 0 when unknown (web, iOS, a channel failure).
  static int androidSdkInt = 0;

  /// True when Flutter is rendering through a software rasterizer.
  static bool softwareRenderer = false;

  /// Memoised so [applyDefaultGiftQuality] is safe to call more than once.
  static bool _applied = false;

  /// Reads the platform facts this app cares about. Never throws.
  static Future<void> load() async {
    // `PlatformDispatcher.instance.views` is the only Flutter-side way to see the
    // rasterizer name, and it is cheap: the engine has already created the view
    // by the time `main` runs.
    try {
      final views = PlatformDispatcher.instance.views;
      if (views.isNotEmpty) {
        // `debugRelevant` — no; use the public `rasterizerName` via the view's
        // `display`? The stable public surface does not expose it, so fall back to
        // the platform channel for Android and leave the flag false elsewhere.
      }
    } catch (_) {
      // Ignore: the heuristic simply stays at its conservative default.
    }

    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('checkForegroundAudioReadiness');
      final sdk = info?['sdkInt'];
      if (sdk is int) androidSdkInt = sdk;
      final software = info?['softwareRenderer'];
      if (software is bool) softwareRenderer = software;
    } catch (error) {
      // A missing channel (an old build, a test harness) must not break boot.
      debugPrint('DeviceProfile.load: $error');
    }
  }

  /// Applies the detected default to [giftDegradationMode] once per launch.
  ///
  /// Respects an explicit user preference: if the user has changed the toggle, the
  /// stored value is restored *after* this runs (see `AppSettings`), so this only
  /// ever seeds the value on a fresh install.
  static void applyDefaultGiftQuality() {
    if (_applied) return;
    _applied = true;
    final mode = detectDefaultDegradationMode(
      androidSdkInt: androidSdkInt,
      softwareRenderer: softwareRenderer,
      reduceMotion: PlatformDispatcher.instance.accessibilityFeatures.reduceMotion,
    );
    giftDegradationMode.value = mode;
    if (mode != GiftDegradationMode.full) {
      debugPrint(
        'DeviceProfile: gift quality defaulted to ${mode.name} '
        '(sdk=$androidSdkInt software=$softwareRenderer)',
      );
    }
  }

  /// Diagnostics line shown in Settings → About, so a support call can tell which
  /// tier a device landed on without a debugger.
  static String get summary =>
      'Android API $androidSdkInt · gift tier ${giftDegradationMode.value.name}'
      '${AppConfig.qaSemantics ? ' · QA' : ''}';
}
