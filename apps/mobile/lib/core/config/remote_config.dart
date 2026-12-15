import 'app_config.dart';
import 'feature_flags.dart';

/// Applies the parts of a `GET /config` payload that live on the client.
///
/// Kept as a pure function rather than inline in the splash so the parsing is
/// testable without a widget tree, a network or a provider scope — the three
/// things that made this path untested before and let it stay dead code.
///
/// It owns exactly two fields:
///
///  * `featureFlags` — rollout switches, applied wholesale to [FeatureFlags];
///  * `googleClientId` — a public OAuth client id, so an APK that was not built
///    with `--dart-define=GOOGLE_SERVER_CLIENT_ID` can still offer Google
///    sign-in.
///
/// Everything else in the payload (`gifts`, `minAppVersion`, `legalDisclaimer`)
/// is read by other callers and must not be duplicated here. Unknown keys are
/// ignored: a newer backend must not be able to steer an older app.
void applyRemoteConfig(Map<String, Object?> cfg, FeatureFlags flags) {
  final raw = cfg['featureFlags'];
  if (raw is Map) {
    flags.applyRemote(<String, Object?>{
      for (final entry in raw.entries) '${entry.key}': entry.value,
    });
  }
  AppConfig.applyRemoteGoogleClientId(cfg['googleClientId']);
  final features = cfg['features'];
  if (features is Map) {
    if (features.containsKey('livekit')) {
      AppConfig.applyRemoteLiveKitEnabled(features['livekit'] == true);
    }
    if (features.containsKey('decree147')) {
      AppConfig.applyRemoteDecree147Enabled(features['decree147'] == true);
    }
  }
}
