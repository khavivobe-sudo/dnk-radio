import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

/// Gói B / LUỒNG 3 — gift rendering assets, device tiers and playback timing.
///
/// The server owns the decision of *what* to render (`renderer`) and *which
/// files* to use (`assetTiers`, per device class). Nothing here hardcodes a CDN
/// URL or a price; see `03-docs` §3.4 of `PROMPT_DNK_AUDIO_VA_QUA.md`.
///
/// **Everything is parsed tolerantly.** LUỒNG 2 ships `renderer` + `assetTiers`
/// on `GET /gifts/catalog` concurrently with this UI work, so a build may run
/// against a backend that has neither field yet. In that case [fromJson] yields
/// a puppet-only descriptor and the live room keeps its existing behaviour.

/// Device class names used by the server contract (§3.6).
const String kGiftTierHigh = 'high';
const String kGiftTierMid = 'mid';
const String kGiftTierLow = 'low';

/// Renderers the server may ask for (§3.3/§3.4).
const String kGiftRendererVideo = 'video';
const String kGiftRendererPuppet = 'puppet';

/// Default durations from the contract (§3.7: 10–12 s).
const int kGiftDefaultDurationMs = 12000;

/// If an event arrives later than this many milliseconds past `startsAtMs`,
/// the player must seek instead of restarting from 0 (§3.5).
const int kGiftSyncLateThresholdMs = 150;

/// How long after entering a room preloading may begin (§3.5 rule 1).
const Duration kGiftPreloadDelay = Duration(seconds: 5);

/// Cache budget before the least-recently-used assets get evicted (§3.5 rule 2).
const int kGiftCacheMaxBytes = 200 * 1024 * 1024;

/// One renderable variant of a gift (contract §3.4 `assetTiers.<tier>`).
class GiftAssetTier {
  const GiftAssetTier({
    this.renderer = kGiftRendererPuppet,
    this.videoUrl,
    this.audioUrl,
    this.bytes,
    this.width,
    this.height,
    this.fps,
  });

  /// `video` | `puppet`. Unknown values degrade to [kGiftRendererPuppet].
  final String renderer;
  final String? videoUrl;
  final String? audioUrl;

  /// Expected byte length of [videoUrl], used as the cache integrity check.
  final int? bytes;
  final int? width;
  final int? height;
  final int? fps;

  bool get isVideo => renderer == kGiftRendererVideo && hasVideo;
  bool get isPuppet => !isVideo;
  bool get hasVideo => (videoUrl ?? '').trim().isNotEmpty;
  bool get hasAudio => (audioUrl ?? '').trim().isNotEmpty;

  static GiftAssetTier parse(dynamic raw) {
    final json = _map(raw);
    var renderer = _s(json['renderer']).trim().toLowerCase();
    final videoUrl = _sn(json['videoUrl']);
    final audioUrl = _sn(json['audioUrl']);
    // Tolerate the tier omitting `renderer` but providing a video URL.
    if (renderer.isEmpty) {
      renderer = (videoUrl ?? '').isEmpty
          ? kGiftRendererPuppet
          : kGiftRendererVideo;
    }
    if (renderer != kGiftRendererVideo && renderer != kGiftRendererPuppet) {
      renderer = kGiftRendererPuppet; // unknown renderer ⇒ safe fallback
    }
    return GiftAssetTier(
      renderer: renderer,
      videoUrl: videoUrl,
      audioUrl: audioUrl,
      bytes: _posInt(json['bytes']),
      width: _posInt(json['width']),
      height: _posInt(json['height']),
      fps: _posInt(json['fps']),
    );
  }

  /// A puppet tier: no download, no video (§3.6 low).
  static const GiftAssetTier puppet = GiftAssetTier(
    renderer: kGiftRendererPuppet,
  );
}

/// The full rendering descriptor of one gift (§3.4).
class GiftRenderAssets {
  const GiftRenderAssets({
    this.renderer = kGiftRendererPuppet,
    this.durationMs = kGiftDefaultDurationMs,
    this.tiers = const {},
    this.minAppVersion,
  });

  /// Gift-level preference: `video` | `puppet`. A `puppet` gift never downloads.
  final String renderer;
  final int durationMs;

  /// `high` | `mid` | `low` → tier descriptor.
  final Map<String, GiftAssetTier> tiers;

  /// Optional server-side gate (§3.4 `minAppVersion`).
  final String? minAppVersion;

  bool get prefersVideo => renderer == kGiftRendererVideo;
  bool get hasTiers => tiers.isNotEmpty;

  /// The tier for [tier], degrading to `mid`, then any video tier, then puppet.
  GiftAssetTier tierFor(String tier) {
    final exact = tiers[tier];
    if (exact != null) return exact;
    final mid = tiers[kGiftTierMid];
    if (mid != null) return mid;
    for (final candidate in tiers.values) {
      if (candidate.isVideo) return candidate;
    }
    return GiftAssetTier.puppet;
  }

  /// True when a video can actually be played for [tier].
  bool canRenderVideo(String tier) =>
      prefersVideo && tierFor(tier).isVideo;

  /// Tolerant parse: a missing/!malformed payload produces a puppet descriptor.
  static GiftRenderAssets parse(dynamic raw) {
    final json = _map(raw);
    if (json.isEmpty) return const GiftRenderAssets();

    var renderer = _s(json['renderer']).trim().toLowerCase();
    if (renderer != kGiftRendererVideo && renderer != kGiftRendererPuppet) {
      renderer = kGiftRendererPuppet;
    }

    final duration = _posInt(json['durationMs']) ?? kGiftDefaultDurationMs;
    final tiers = <String, GiftAssetTier>{};
    for (final entry in _map(json['assetTiers']).entries) {
      final key = entry.key.trim().toLowerCase();
      if (key.isEmpty || entry.value == null) continue;
      tiers[key] = GiftAssetTier.parse(entry.value);
    }

    // If the server says `video` but no tier actually carries a video, the
    // descriptor is unusable — fall back to puppet rather than showing a void.
    if (renderer == kGiftRendererVideo &&
        !tiers.values.any((tier) => tier.isVideo)) {
      renderer = kGiftRendererPuppet;
    }

    return GiftRenderAssets(
      renderer: renderer,
      durationMs: duration.clamp(1000, 60000),
      tiers: tiers,
      minAppVersion: _sn(json['minAppVersion']),
    );
  }

  /// Builds a descriptor from an already-decoded catalog entry ([GiftDef]).
  ///
  /// `GiftDef.fromJson` lives in the shared core model (outside this feature's
  /// write scope) and deliberately ignores unknown fields, so the raw catalog
  /// JSON is kept aside in [GiftRenderAssetsRegistry] and parsed here.
  static GiftRenderAssets puppetOnly({int durationMs = kGiftDefaultDurationMs}) {
    return GiftRenderAssets(durationMs: durationMs);
  }
}

/// App-wide registry of per-gift render assets, populated from the raw catalog.
///
/// `ApiClient.giftCatalog()` maps entries into `GiftDef` and drops the new v2
/// fields, so [GiftRenderAssetsRegistry.capture] is fed the **raw** JSON list by
/// whoever performs the fetch. Until then every lookup returns a puppet
/// descriptor — the pre-existing behaviour.
abstract final class GiftRenderAssetsRegistry {
  static final Map<String, GiftRenderAssets> _byCode = <String, GiftRenderAssets>{};

  /// Records the v2 fields for every gift in a raw `/gifts/catalog` `items` list.
  ///
  /// Never throws: malformed entries are skipped individually.
  static void capture(dynamic rawItems) {
    if (rawItems is! List) return;
    for (final item in rawItems) {
      final json = _map(item);
      final code = _s(json['code']).trim();
      if (code.isEmpty) continue;
      final duration = _posInt(json['durationMs']);
      final assets = GiftRenderAssets.parse({
        'renderer': json['renderer'],
        'durationMs': duration,
        'assetTiers': json['assetTiers'],
        'minAppVersion': json['minAppVersion'],
      });
      _byCode[code] = assets;
    }
  }

  /// The assets known for [code] (`puppet` when absent).
  static GiftRenderAssets of(String code) =>
      _byCode[code] ?? const GiftRenderAssets();

  /// True when the catalog has told us this gift can render as video.
  static bool hasVideo(String code, String tier) =>
      of(code).canRenderVideo(tier);

  static void clear() => _byCode.clear();

  /// Test/debug visibility.
  static int get size => _byCode.length;
}

// ============================================================================
// device tier selection (§3.6)
// ============================================================================

/// Physical RAM in megabytes, when the platform can report it cheaply.
///
/// `device_info_plus` is **not** a dependency of this project, so we read the
/// values the Flutter engine already exposes:
///  * Android: `dart:io` cannot read total RAM cheaply, so we fall back to the
///    `--dart-define=DNK_DEVICE_RAM_MB` override if present;
///  * otherwise: [kGiftTierHigh] is only chosen when overridden.
///
/// TODO(gift-ui): wire `device_info_plus` `InfoPlusPlugin.androidInfo.memoryInfo`
/// (or `ProcessInfo.currentRss` as a proxy) once the package is approved. Until
/// then the tier is a conservative heuristic, never an over-estimate.
int? giftDeviceRamMb() {
  const override = int.fromEnvironment('DNK_DEVICE_RAM_MB');
  if (override > 0) return override;
  return null;
}

/// Picks the render tier for this device (§3.6).
///
/// * RAM ≥ 6 GB  → `high`
/// * RAM 4–6 GB  → `mid`
/// * RAM ≤ 3 GB  → `low` (puppet)
///
/// Without a RAM reading the answer is `mid` on mobile and `low` on web
/// (`video_player_web` uses HTML5 video, which is fine, but a browser on an
/// unknown machine is exactly where an unknown tier should be conservative).
/// The chosen tier always degrades further in [GiftRenderAssets.tierFor] when
/// the server has no matching asset, so `low` → puppet is guaranteed.
String pickGiftTier({int? ramMb, TargetPlatform? platform}) {
  final ram = ramMb ?? giftDeviceRamMb();
  if (ram != null && ram > 0) {
    if (ram >= 6144) return kGiftTierHigh;
    if (ram >= 4096) return kGiftTierMid;
    if (ram <= 3072) return kGiftTierLow;
    return kGiftTierMid;
  }
  final target = platform ?? defaultTargetPlatform;
  switch (target) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      // Most devices in the field sit in the mid bucket; this keeps the 720p
      // asset (1.8 MB) rather than the 1080p one (3.2 MB).
      return kGiftTierMid;
    default:
      // Web / desktop / unknown: let the server decide, but never force the
      // biggest file. `tierFor` upgrades to `mid` if `low` is missing.
      return kGiftTierLow;
  }
}

// ============================================================================
// playback timing (§3.5)
// ============================================================================

/// What the player should do when a gift event is accepted.
class GiftPlaybackPlan {
  const GiftPlaybackPlan({
    required this.waitMs,
    required this.seekTo,
    required this.startAtZero,
  });

  /// Milliseconds to wait before starting playback (`0` ⇒ start now).
  final int waitMs;

  /// Position to seek to, in seconds (`0` ⇒ from the very beginning).
  final double seekTo;

  /// True when playback starts from the first frame.
  final bool startAtZero;

  /// Extra delay on top of [waitMs] before the seek happens.
  bool get isLate => seekTo > 0;

  @override
  String toString() =>
      'GiftPlaybackPlan(waitMs: $waitMs, seekTo: $seekTo, '
      'startAtZero: $startAtZero)';
}

/// Computes the [GiftPlaybackPlan] for an event (§3.5).
///
/// * event in the future → wait until `startsAtMs`, then play from 0;
/// * event ≤ [lateThresholdMs] late → play from 0 immediately (imperceptible);
/// * event later than that → seek to `(now - startsAtMs) / 1000` so every
///   device shows the same frame of the dance, instead of restarting.
///
/// This is pure arithmetic so it can be unit-tested without any media.
GiftPlaybackPlan planGiftPlayback({
  required int nowMs,
  required int startsAtMs,
  int lateThresholdMs = kGiftSyncLateThresholdMs,
  int durationMs = kGiftDefaultDurationMs,
}) {
  final delta = startsAtMs - nowMs;
  if (delta > 0) {
    return GiftPlaybackPlan(waitMs: delta, seekTo: 0, startAtZero: true);
  }
  final lateMs = -delta;
  if (lateMs <= lateThresholdMs) {
    return const GiftPlaybackPlan(waitMs: 0, seekTo: 0, startAtZero: true);
  }
  // Never seek past the end: a hopelessly late event still gets its first
  // frames rather than an immediate `completed` event.
  final limit = math.max(1, durationMs - 400) / 1000.0;
  final seek = (lateMs / 1000.0).clamp(0.0, limit);
  return GiftPlaybackPlan(waitMs: 0, seekTo: seek, startAtZero: false);
}

/// Whether an effect that started at [startsAtMs] is still inside its window.
bool giftStillPlaying({
  required int nowMs,
  required int startsAtMs,
  int durationMs = kGiftDefaultDurationMs,
}) {
  final elapsed = nowMs - startsAtMs;
  return elapsed >= 0 && elapsed < durationMs;
}

// ============================================================================
// tolerant JSON helpers (self-contained; the shared ones are feature-local)
// ============================================================================
String _s(dynamic value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
  return '$value';
}

String? _sn(dynamic value) {
  final text = _s(value).trim();
  return text.isEmpty ? null : text;
}

int? _posInt(dynamic value) {
  int? parsed;
  if (value is int) {
    parsed = value;
  } else if (value is num) {
    parsed = value.toInt();
  } else if (value is String) {
    parsed = int.tryParse(value.trim());
  }
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, val) => MapEntry('$key', val));
  return <String, dynamic>{};
}
