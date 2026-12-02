part of 'chang_e_painters.dart';

// =============================================================================
// ⛔ REMOVED FOR COPYRIGHT REASONS — 2026-11-03
//
// This file used to load `assets/gift/chang_e_motion.json`: 16 motion curves
// baked by running MediaPipe PoseLandmarker over 321 frames of a THIRD PARTY's
// 26.75 s TikTok reference video (`@co_trang_quan0`). That data is derived from
// someone else's choreography and video, so it must not ship.
//
// The asset file has been DELETED and quarantined outside the repo
// (`_legal_quarantine/chang_e_motion.json.PIRATED`). See
// `03-docs/ASSET_LICENSE_AUDIT.md` for the full legal audit.
//
// WHAT HAPPENS NOW: [ChangEMotion.ensureLoaded] still runs but the asset is
// absent, so it logs one debug line and leaves `isReady == false`. The puppet in
// `chang_e_puppet.dart` then falls back to `_fallbackPose()` — a purely
// procedurally generated sway (`sin(t·2π/4)`, `sin(t·2π/2.6)`), authored from
// nothing but maths. No third-party motion data is involved.
//
// ⚠️ DO NOT re-add a `chang_e_motion.json` unless you can prove the motion was
//    authored originally for this project (commission a choreographer/animator
//    and keep the contract). Re-tracking another video does NOT make it clean.
//
// The curve names below are retained so the fallback rig and any future
// ORIGINAL motion source can share the same shape:
//
//   hipX, hipY           whole-body translate            (× ~0.02 of the canvas)
//   bodyTurn             whole-body yaw / x-scale spin illusion
//   lean                 torso lean                      (× ~0.35 rad)
//   torsoTwist           torso rotate + shoulder-line tilt
//   hipTurn              pelvis counter-rotation
//   headTilt, headTurn   head bone tilt / yaw
//   lShoulder, rShoulder shoulder rotation of each arm
//   lElbow, rElbow       elbow flexion (upper arm + forearm bones)
//   lWristX/Y, rWristX/Y hand offset — the painted moon hangs off the LEFT hand
//
// The JSON is decoded once and cached; sampling is a linear interpolation at
// `idx = t * fps`, allocated nowhere per frame.
// =============================================================================

/// One sampled frame of the tracked choreography (values are raw curve units).
class ChangEMotionPose {
  const ChangEMotionPose({
    required this.hipX,
    required this.hipY,
    required this.hipTurn,
    required this.lean,
    required this.torsoTwist,
    required this.headTilt,
    required this.headTurn,
    required this.lShoulder,
    required this.lElbow,
    required this.rShoulder,
    required this.rElbow,
    required this.lWristX,
    required this.lWristY,
    required this.rWristX,
    required this.rWristY,
    required this.bodyTurn,
  });

  final double hipX;
  final double hipY;
  final double hipTurn;
  final double lean;
  final double torsoTwist;
  final double headTilt;
  final double headTurn;
  final double lShoulder;
  final double lElbow;
  final double rShoulder;
  final double rElbow;
  final double lWristX;
  final double lWristY;
  final double rWristX;
  final double rWristY;
  final double bodyTurn;
}

abstract final class ChangEMotion {
  static const String assetKey = 'assets/gift/chang_e_motion.json';
  static const int fps = 30;
  static const double duration = 14.0;

  static const List<String> _curveNames = <String>[
    'hipX',
    'hipY',
    'hipTurn',
    'lean',
    'torsoTwist',
    'headTilt',
    'headTurn',
    'lShoulder',
    'lElbow',
    'rShoulder',
    'rElbow',
    'lWristX',
    'lWristY',
    'rWristX',
    'rWristY',
    'bodyTurn',
  ];

  static Map<String, Float32List>? _curves;
  static Future<void>? _pending;

  /// Bumped when the motion timeline finishes decoding.
  static final ValueNotifier<int> _epoch = ValueNotifier<int>(0);

  static Listenable get changes => _epoch;
  static bool get isReady => _curves != null;

  /// Decodes the (optional) choreography once. Never throws.
  ///
  /// COPYRIGHT NOTE (2026-11-03): the tracked asset was removed, so in the
  /// shipped app this now resolves to `false` and the puppet uses its
  /// procedural `_fallbackPose()`. The manifest probe below keeps that path
  /// completely silent — without it, `rootBundle.loadString` would raise an
  /// unhandled async error (it surfaces in the widget test zone even though
  /// [_decode] catches it), which is exactly the A8 "probe the manifest, never
  /// speculate a load" rule already applied to the audio assets.
  static Future<void> ensureLoaded() {
    if (_curves != null) return Future<void>.value();
    final pending = _pending;
    if (pending != null) return pending;
    return _pending = _decode().whenComplete(() => _pending = null);
  }

  /// True when [assetKey] is actually bundled. Returns false on engines without
  /// an [AssetManifest] (very old releases) so callers degrade to the fallback.
  static Future<bool> _assetExists() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      return manifest.listAssets().contains(assetKey);
    } catch (_) {
      return false;
    }
  }

  static Future<void> _decode() async {
    // Probe first: a legally-removed asset must not be speculatively loaded.
    if (!await _assetExists()) return;
    try {
      final raw = await rootBundle.loadString(assetKey);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final rawCurves = decoded['curves'];
      if (rawCurves is! Map<String, dynamic>) return;
      final parsed = <String, Float32List>{};
      for (final name in _curveNames) {
        final list = rawCurves[name];
        if (list is! List) continue;
        final values = Float32List(list.length);
        for (var i = 0; i < list.length; i++) {
          final v = list[i];
          values[i] = v is num ? v.toDouble() : 0;
        }
        if (values.isNotEmpty) parsed[name] = values;
      }
      if (parsed.isEmpty) return;
      _curves = parsed;
      _epoch.value++;
    } catch (error) {
      debugPrint('ChangEMotion: could not decode $assetKey ($error)');
    }
  }

  /// Linear interpolation of the named curve at [seconds] (clamped).
  static double sample(String name, double seconds, {double fallback = 0}) {
    final curves = _curves;
    if (curves == null) return fallback;
    final values = curves[name];
    if (values == null || values.length < 2) return fallback;
    final pos = (seconds * fps).clamp(0.0, values.length - 1.0);
    final i = pos.floor();
    final f = pos - i;
    if (i >= values.length - 1) return values[values.length - 1].toDouble();
    final a = values[i];
    final b = values[i + 1];
    return a + (b - a) * f;
  }

  /// Samples every retargeted curve for scene time [t] (seconds).
  static ChangEMotionPose poseAt(double t) {
    return ChangEMotionPose(
      hipX: sample('hipX', t),
      hipY: sample('hipY', t),
      hipTurn: sample('hipTurn', t),
      lean: sample('lean', t),
      torsoTwist: sample('torsoTwist', t),
      headTilt: sample('headTilt', t),
      headTurn: sample('headTurn', t),
      lShoulder: sample('lShoulder', t),
      lElbow: sample('lElbow', t),
      rShoulder: sample('rShoulder', t),
      rElbow: sample('rElbow', t),
      lWristX: sample('lWristX', t),
      lWristY: sample('lWristY', t),
      rWristX: sample('rWristX', t),
      rWristY: sample('rWristY', t),
      bodyTurn: sample('bodyTurn', t),
    );
  }
}

Future<void> precacheChangEMotion() => ChangEMotion.ensureLoaded();
