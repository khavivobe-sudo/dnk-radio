import 'package:dnk_radio/core/config/app_config.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/config/remote_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// `/config` is the only channel by which a running deployment can change how an
/// installed app behaves. Before this, `FeatureFlags.applyRemote()` was
/// implemented, documented and tested — and never called, so every flag was
/// permanently frozen at its compile-time default. These tests pin the two
/// fields the client takes from that payload.
void main() {
  group('applyRemoteConfig', () {
    test('applies alongside featureFlags and googleClientId together', () {
      final flags = FeatureFlags();
      applyRemoteConfig(<String, Object?>{
        'featureFlags': <String, Object?>{'live_reactions': false},
        'googleClientId': '123-abc.apps.googleusercontent.com',
      }, flags);

      expect(flags.isOn(FeatureFlag.liveReactions), isFalse);
      expect(flags.sourceOf(FeatureFlag.liveReactions), FeatureFlagSource.remote);
      expect(
        AppConfig.effectiveGoogleServerClientId,
        '123-abc.apps.googleusercontent.com',
      );
    });

    test('an old backend without the field leaves compiled values alone', () {
      final flags = FeatureFlags();
      applyRemoteConfig(<String, Object?>{
        'gifts': const <Object>[],
        'minAppVersion': '1.0.0',
      }, flags);

      expect(flags.isOn(FeatureFlag.liveAtmosphere), isTrue);
      expect(flags.snapshot.values.every((v) => v == true || v == false), isTrue);
    });

    test('a malformed features map is ignored rather than crashing', () {
      final flags = FeatureFlags();
      expect(
        () => applyRemoteConfig(<String, Object?>{'featureFlags': 'not-a-map'}, flags),
        returnsNormally,
      );
      expect(flags.isOn(FeatureFlag.liveAtmosphere), isTrue);
    });

    test('a non-string googleClientId does not clear the current value', () {
      // Compared against the value *before* the call rather than the compile-time
      // constant: the remote override is static, so a preceding test may have set
      // one. What matters is that a malformed field is a no-op.
      final before = AppConfig.effectiveGoogleServerClientId;
      applyRemoteConfig(<String, Object?>{'googleClientId': 42}, FeatureFlags());
      expect(AppConfig.effectiveGoogleServerClientId, before);
    });

    test('a blank googleClientId is ignored, not treated as "no Google"', () {
      final before = AppConfig.effectiveGoogleServerClientId;
      applyRemoteConfig(<String, Object?>{'googleClientId': '   '}, FeatureFlags());
      expect(AppConfig.effectiveGoogleServerClientId, before);
    });

    test('a later payload can correct an earlier one', () {
      final flags = FeatureFlags();
      applyRemoteConfig(<String, Object?>{'googleClientId': 'first'}, flags);
      expect(AppConfig.effectiveGoogleServerClientId, 'first');

      applyRemoteConfig(<String, Object?>{'googleClientId': 'second'}, flags);
      expect(AppConfig.effectiveGoogleServerClientId, 'second');
    });
  });
}
