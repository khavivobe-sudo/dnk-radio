import 'dart:async';

import 'package:flutter/foundation.dart';

import '../storage/local_store.dart';

/// Runtime feature flags.
///
/// ## Why this exists
///
/// Every new capability in this app currently ships as "compiled in or not". That
/// means a rollout is all-or-nothing: if a new live-room effect misbehaves on a
/// mid-range Android phone, the only remedy is a new APK and a store review.
///
/// Flags fix that. A flag is resolved in three layers, most specific first:
///
///  1. **Remote** — values fetched from the backend (`/config`), so a flag can be
///     flipped for everyone without a release.
///  2. **Local override** — a value persisted on the device, used by QA and by the
///     "developer options" sheet.
///  3. **Compile-time default** — `bool.fromEnvironment`, so a demo build can ship
///     with a flag baked on.
///
/// ## Rules that keep flags from rotting
///
///  * Every flag has an owner and a review date in its doc comment.
///  * A flag that has been at 100 % for more than two releases should be deleted,
///    not left in place — a stale flag is a second code path nobody tests.
///  * Flags are read through [FeatureFlags.isOn], never by reading the map, so the
///    resolution order cannot be bypassed by accident.
///  * Reads are synchronous and allocation-free after the first lookup: the map is
///    resolved once per change, not per call. A flag check inside `build()` must be
///    as cheap as a field read.
class FeatureFlags {
  FeatureFlags({this._store}) {
    // Resolve immediately: a flag read before `load()` must still report its
    // compile-time default rather than an empty map.
    _rebuild();
  }

  /// Persisted local overrides (QA / developer options).
  final LocalStore? _store;


  /// Resolved values. Rebuilt only when a layer changes.
  Map<String, bool> _resolved = const <String, bool>{};

  /// Remote values as received.
  Map<String, bool> _remote = const <String, bool>{};

  /// Local overrides as loaded/persisted.
  final Map<String, bool> _local = <String, bool>{};

  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Fires whenever the resolved set changes, so widgets can rebuild.
  Stream<void> get changes => _changes.stream;

  /// Current resolved values (debug display).
  Map<String, bool> get snapshot => Map<String, bool>.unmodifiable(_resolved);

  /// Loads persisted overrides. Call once at boot, before `runApp`.
  Future<void> load() async {
    final store = _store;
    if (store == null) {
      _rebuild();
      return;
    }
    for (final flag in FeatureFlag.values) {
      final stored = store.flagOverride(flag.key);
      if (stored != null) _local[flag.key] = stored;
    }
    _rebuild();
  }

  /// Applies a remote payload (from `/config` → `features`).
  ///
  /// Unknown keys are ignored on purpose: a newer backend must not be able to make
  /// an older app behave unpredictably.
  void applyRemote(Map<String, Object?>? raw) {
    if (raw == null) return;
    final next = <String, bool>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      if (value is bool) {
        next[entry.key] = value;
      } else if (value is num) {
        next[entry.key] = value != 0;
      } else if (value is String) {
        final normalised = value.toLowerCase().trim();
        if (normalised == 'true' || normalised == '1') next[entry.key] = true;
        if (normalised == 'false' || normalised == '0') next[entry.key] = false;
      }
    }
    if (mapEquals(next, _remote)) return;
    _remote = next;
    _rebuild();
  }

  /// Sets a local override and persists it.
  Future<void> setLocal(FeatureFlag flag, bool value) async {
    _local[flag.key] = value;
    _rebuild();
    await _store?.setFlagOverride(flag.key, value);
  }

  /// Removes a local override, falling back to remote/default.
  Future<void> clearLocal(FeatureFlag flag) async {
    _local.remove(flag.key);
    _rebuild();
    await _store?.clearFlagOverride(flag.key);
  }

  /// True when [flag] is enabled.
  ///
  /// Synchronous and O(1) after resolution: this is called from `build()`.
  bool isOn(FeatureFlag flag) => _resolved[flag.key] ?? flag.fallback;

  /// True when the value comes from a local override (for the debug UI).
  bool hasLocalOverride(FeatureFlag flag) => _local.containsKey(flag.key);

  /// True when the value comes from the backend.
  bool hasRemoteValue(FeatureFlag flag) => _remote.containsKey(flag.key);

  /// Where [flag]'s current value came from.
  FeatureFlagSource sourceOf(FeatureFlag flag) {
    if (_local.containsKey(flag.key)) return FeatureFlagSource.local;
    if (_remote.containsKey(flag.key)) return FeatureFlagSource.remote;
    return FeatureFlagSource.standard;
  }

  void _rebuild() {
    final next = <String, bool>{};
    for (final flag in FeatureFlag.values) {
      next[flag.key] = _local[flag.key] ?? _remote[flag.key] ?? flag.fallback;
    }
    if (mapEquals(next, _resolved)) return;
    _resolved = next;
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> dispose() async {
    await _changes.close();
  }
}

/// Where a flag's current value came from.
enum FeatureFlagSource { standard, remote, local }

/// Every flag the app understands.
///
/// Adding a flag: give it a `key` (the backend field name), a `fallback`, and a
/// doc comment naming the owner and the review release.
enum FeatureFlag {
  /// Live-room atmosphere painters (aurora, shafts, motes, reactive bloom).
  ///
  /// Owner: live. Review: v4.2 — if no FPS complaints, delete the flag and ship on.
  liveAtmosphere('live_atmosphere', fallback: true),

  /// Floating emoji reactions in the live room.
  ///
  /// Owner: live. Review: v4.2.
  liveReactions('live_reactions', fallback: true),

  /// Room themes (DJ-selectable backgrounds).
  ///
  /// Owner: live. Review: v4.2.
  liveRoomThemes('live_room_themes', fallback: true),

  /// Render the video tier for gifts; false forces the puppet/low path.
  ///
  /// Owner: gift. This is a genuine kill switch: if a device cannot decode the
  /// clips, turning it off must immediately fall back to the painted path.
  giftVideoTiers('gift_video_tiers', fallback: true),

  /// Cinematic post-process on gift playback (bloom, grade, grain).
  ///
  /// Owner: gift. Off = faster, flatter; useful on very low-end devices.
  giftPostProcess('gift_post_process', fallback: true),

  /// The animated community stories rail.
  ///
  /// Owner: social. Review: v4.2.
  socialStories('social_stories', fallback: true),

  /// Poll widget on post cards.
  ///
  /// Owner: social.
  socialPolls('social_polls', fallback: true),

  /// Community groups.
  ///
  /// Owner: social. Default OFF: the backend endpoints may not be deployed yet,
  /// and a 404 in a primary tab is worse than a hidden feature.
  socialCommunities('social_communities', fallback: false),

  /// Animated motion throughout the app (respects the OS reduce-motion setting
  /// on top of this).
  ///
  /// Owner: design. A global kill switch for devices that struggle.
  richMotion('rich_motion', fallback: true),

  /// Developer options sheet (long-press the version label).
  ///
  /// Owner: platform. Compile-time off in release builds unless overridden.
  developerOptions('developer_options', fallback: kDebugMode);

  const FeatureFlag(this.key, {required this.fallback});

  /// Field name in the backend `/config` -> `features` payload.
  final String key;

  /// Value used when neither the backend nor a local override supplies one.
  final bool fallback;
}