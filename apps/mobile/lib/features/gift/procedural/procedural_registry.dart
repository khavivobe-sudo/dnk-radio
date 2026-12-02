import '../painted/painted_gift_scene.dart';
import 'procedural_types.dart';
import 'scenes_a.dart';
import 'scenes_b.dart';

/// The ten procedural 3D gifts, and the mapping that hands them to the video
/// catalogue as a fallback.
///
/// ## Why these codes
///
/// `PaintedGiftAssets` is keyed by gift code and the backend catalogue is the
/// source of truth for what a user can buy. These ten codes are **new** — they
/// do not overwrite any released gift — so adding them cannot change what an
/// existing gift looks like. Each one is also addressable by effect name
/// (`procedural_<code>`), which is how the backend can re-skin an existing gift
/// onto a procedural renderer without an app release.
///
/// ## The fallback map
///
/// The six v4.0.0 gifts are pre-rendered MP4s with a `puppet` low tier. A
/// `puppet` tier is a small sprite burst: on a device that cannot decode the
/// clip (an old codec, no storage, a failed download) the user pays for a 1499
/// diamond gift and sees a sparkle. [videoFallbacks] gives each of those six a
/// real 3D scene drawn on the same frame budget as everything else, so the
/// worst case is now a full-screen procedural effect instead of a flicker.
///
/// The video path still wins whenever the clip is ready (see
/// `gift_effect_host._buildOverlay`); this is strictly a floor, not a
/// replacement.
abstract final class ProceduralGifts {
  /// The ten procedural gifts, in catalogue order.
  static const List<ProceduralSpec> all = <ProceduralSpec>[
    GoldenDragonSpec(),
    DiamondRainSpec(),
    CrownSpec(),
    RosesSpec(),
    SpaceshipSpec(),
    TeddyBearSpec(),
    FireworksSpec(),
    LaserGunSpec(),
    GoldenCageSpec(),
    SnowStormSpec(),
  ];

  /// Gift code → scene.
  static Map<String, PaintedGiftScene> get scenes => <String, PaintedGiftScene>{
        for (final spec in all) spec.code: ProceduralGiftScene(spec),
      };

  /// Best-fit procedural scene for each pre-rendered catalogue gift.
  ///
  /// Chosen on colour and motion, because the fallback has to read as the *same
  /// gift* at a glance: a cold light field for the aurora, cut stones for the
  /// crystal, fire for the ember, gold for the halo and the sun, and the
  /// heaviest dark scene for the void.
  static Map<String, PaintedGiftScene> get videoFallbacks => <String, PaintedGiftScene>{
        'aurora': const ProceduralGiftScene(SnowStormSpec()),
        'crystal': const ProceduralGiftScene(DiamondRainSpec()),
        'ember': const ProceduralGiftScene(FireworksSpec()),
        'halo': const ProceduralGiftScene(CrownSpec()),
        'solar': const ProceduralGiftScene(GoldenDragonSpec()),
        'void': const ProceduralGiftScene(GoldenCageSpec()),
      };

  /// Effect-name aliases: `procedural_gau`, `procedural_bao_tuyet`, …
  ///
  /// The host resolves by code first, so these exist for the server: a gift's
  /// `effect` field can point at a procedural scene directly.
  static const Map<String, String> effectAliases = <String, String>{
    'procedural_rong_vang': 'rongvang_proc',
    'procedural_kim_cuong': 'kimcuong_proc',
    'procedural_vuong_mien': 'vuongmien_proc',
    'procedural_bong_hong': 'bonghong_proc',
    'procedural_phi_thuyen': 'phithuyen_proc',
    'procedural_gau_bong': 'gau_proc',
    'procedural_phao_hoa': 'phoahoa_proc',
    'procedural_sung_laser': 'sunglaser_proc',
    'procedural_long_chim': 'longchim_proc',
    'procedural_bao_tuyet': 'baotuyet_proc',
  };
}
