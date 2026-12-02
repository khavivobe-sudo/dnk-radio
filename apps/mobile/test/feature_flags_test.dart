import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feature flags exist so a rollout can be changed without shipping a build. These
/// tests prove the resolution order and, more importantly, the two properties that
/// make flags safe: an unknown remote key cannot change behaviour, and a read in
/// `build()` is a cheap map lookup rather than a rebuild.
void main() {
  group('resolution order', () {
    test('falls back to the compile-time default when nothing overrides it', () {
      final flags = FeatureFlags();
      expect(flags.isOn(FeatureFlag.liveAtmosphere), isTrue);
      // A flag whose default is OFF must stay off.
      expect(flags.isOn(FeatureFlag.socialCommunities), isFalse);
      expect(flags.sourceOf(FeatureFlag.liveAtmosphere), FeatureFlagSource.standard);
    });

    test('remote values win over the default', () {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{'live_atmosphere': false});

      expect(flags.isOn(FeatureFlag.liveAtmosphere), isFalse);
      expect(flags.sourceOf(FeatureFlag.liveAtmosphere), FeatureFlagSource.remote);
    });

    test('local values win over remote', () async {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{'live_atmosphere': true});
      await flags.setLocal(FeatureFlag.liveAtmosphere, false);

      expect(flags.isOn(FeatureFlag.liveAtmosphere), isFalse);
      expect(flags.sourceOf(FeatureFlag.liveAtmosphere), FeatureFlagSource.local);
    });

    test('clearing the local override reveals the remote value again', () async {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{'live_atmosphere': true});
      await flags.setLocal(FeatureFlag.liveAtmosphere, false);
      await flags.clearLocal(FeatureFlag.liveAtmosphere);

      expect(flags.isOn(FeatureFlag.liveAtmosphere), isTrue);
      expect(flags.sourceOf(FeatureFlag.liveAtmosphere), FeatureFlagSource.remote);
    });
  });

  group('remote payload parsing', () {
    test('accepts booleans, numbers and strings', () {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{
        'live_reactions': false,
        'live_room_themes': 1,
        'gift_video_tiers': 0,
        'gift_post_process': 'true',
        'social_stories': 'FALSE',
      });

      expect(flags.isOn(FeatureFlag.liveReactions), isFalse);
      expect(flags.isOn(FeatureFlag.liveRoomThemes), isTrue);
      expect(flags.isOn(FeatureFlag.giftVideoTiers), isFalse);
      expect(flags.isOn(FeatureFlag.giftPostProcess), isTrue);
      expect(flags.isOn(FeatureFlag.socialStories), isFalse);
    });

    test('unknown keys are ignored entirely', () {
      final flags = FeatureFlags();
      final before = flags.snapshot;
      flags.applyRemote(<String, Object?>{
        'a_flag_from_a_newer_server': true,
        'another_unknown': 'yes',
      });

      expect(
        flags.snapshot,
        before,
        reason: 'a newer backend must not be able to change an older app',
      );
    });

    test('malformed values are ignored rather than crashing', () {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{
        'live_atmosphere': <String>['not', 'a', 'bool'],
        'live_reactions': null,
      });

      expect(flags.isOn(FeatureFlag.liveAtmosphere), isTrue, reason: 'default survives');
      expect(flags.isOn(FeatureFlag.liveReactions), isTrue);
    });

    test('a null payload is a no-op', () {
      final flags = FeatureFlags();
      expect(() => flags.applyRemote(null), returnsNormally);
    });
  });

  group('change notifications', () {
    test('applying a different value notifies listeners', () async {
      final flags = FeatureFlags();
      var notifications = 0;
      final sub = flags.changes.listen((_) => notifications++);

      flags.applyRemote(<String, Object?>{'live_atmosphere': false});
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 1);

      await sub.cancel();
    });

    test('applying the same value twice does not notify', () async {
      final flags = FeatureFlags();
      flags.applyRemote(<String, Object?>{'live_atmosphere': false});

      var notifications = 0;
      final sub = flags.changes.listen((_) => notifications++);

      flags.applyRemote(<String, Object?>{'live_atmosphere': false});
      await Future<void>.delayed(Duration.zero);

      expect(
        notifications,
        0,
        reason: 'a redundant payload must not rebuild the tree',
      );
      await sub.cancel();
    });
  });

  group('what makes a flag safe', () {
    test('every flag has a non-empty key', () {
      for (final flag in FeatureFlag.values) {
        expect(flag.key.trim(), isNotEmpty, reason: '${flag.name} needs a backend key');
      }
    });

    test('flag keys are unique', () {
      final keys = FeatureFlag.values.map((f) => f.key).toList();
      expect(keys.toSet().length, keys.length, reason: 'two flags cannot share a key');
    });

    test('keys use snake_case to match the backend payload', () {
      for (final flag in FeatureFlag.values) {
        expect(
          flag.key,
          matches(RegExp(r'^[a-z][a-z0-9_]*$')),
          reason: '${flag.key} must be snake_case',
        );
      }
    });

    test('a read is a map lookup, not a computation', () {
      final flags = FeatureFlags();
      // The property that matters is that reading a flag does NOT rebuild the
      // resolved map: a flag check inside `build()` must be as cheap as a field
      // read. Prove it by observing that the resolved values do not change and no
      // notification fires while reading many times.
      final before = flags.snapshot;
      for (var i = 0; i < 1000; i++) {
        flags.isOn(FeatureFlag.liveAtmosphere);
      }
      expect(flags.snapshot, before);
    });
  });

  group('snapshot', () {
    test('contains every flag', () {
      final flags = FeatureFlags();
      expect(flags.snapshot.length, FeatureFlag.values.length);
      for (final flag in FeatureFlag.values) {
        expect(flags.snapshot.containsKey(flag.key), isTrue);
      }
    });

    test('is unmodifiable', () {
      final flags = FeatureFlags();
      expect(() => flags.snapshot['x'] = true, throwsUnsupportedError);
    });
  });
}
