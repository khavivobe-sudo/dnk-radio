// Low-end device handling (v7.1.0).
//
// The app now installs on Android 6 and must stay smooth on 2015-era hardware.
// This file pins the two decisions that make that true:
//
//  * a weak device defaults to a cheaper gift-effect tier;
//  * a capable device is NEVER downgraded by accident.
//
// The second half matters more than the first: over-eager degradation silently
// robs good phones of the thing that makes the app look expensive.
import 'package:dnk_radio/features/gift/gift_safe_zone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('detectDefaultDegradationMode', () {
    test('a modern Android phone keeps the full GPU effect', () {
      expect(
        detectDefaultDegradationMode(androidSdkInt: 34, softwareRenderer: false, reduceMotion: false),
        GiftDegradationMode.full,
      );
      expect(
        detectDefaultDegradationMode(androidSdkInt: 30, softwareRenderer: false, reduceMotion: false),
        GiftDegradationMode.full,
      );
    });

    test('Android 6–7.1 defaults to the vector tier (no video decode)', () {
      for (final sdk in [23, 24, 25]) {
        expect(
          detectDefaultDegradationMode(androidSdkInt: sdk, softwareRenderer: false, reduceMotion: false),
          GiftDegradationMode.reduced,
          reason: 'API $sdk is the 2015-16 hardware band and must not decode video gifts',
        );
      }
    });

    test('Android 8+ keeps the full effect', () {
      expect(
        detectDefaultDegradationMode(androidSdkInt: 26, softwareRenderer: false, reduceMotion: false),
        GiftDegradationMode.full,
      );
    });

    test('a software renderer drops all the way to static', () {
      // No GPU means even a vector scene is painted on the CPU.
      expect(
        detectDefaultDegradationMode(androidSdkInt: 34, softwareRenderer: true, reduceMotion: false),
        GiftDegradationMode.staticFallback,
      );
    });

    test('the OS reduce-motion setting wins over hardware', () {
      // The user explicitly asked for less motion; honour it even on a flagship.
      expect(
        detectDefaultDegradationMode(androidSdkInt: 34, softwareRenderer: false, reduceMotion: true),
        GiftDegradationMode.reduced,
      );
    });

    test('an unknown SDK level is treated as capable', () {
      // 0 is what web/iOS/a failed channel returns. Guessing "slow" there would
      // degrade every non-Android platform.
      expect(
        detectDefaultDegradationMode(androidSdkInt: 0, softwareRenderer: false, reduceMotion: false),
        GiftDegradationMode.full,
      );
    });

    test('software rendering beats an old SDK', () {
      // Both signals point down; the stronger one (static) must win.
      expect(
        detectDefaultDegradationMode(androidSdkInt: 23, softwareRenderer: true, reduceMotion: false),
        GiftDegradationMode.staticFallback,
      );
    });
  });

}
