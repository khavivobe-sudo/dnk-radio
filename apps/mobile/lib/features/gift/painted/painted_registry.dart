import '../../../core/models/models.dart';
import '../gift3d/chang_e_3d_scene.dart';
import '../gift3d/gift3d_detail_scenes.dart';
import '../gift3d/gift3d_detail_scenes2.dart';
import '../gift3d/gift3d_scenes.dart';
import '../gift3d/gift3d_scenes2.dart';
import 'art_scenes.dart';
import 'cinematic_scenes.dart';
import 'classic_gift_scenes.dart';
import 'countryside_couple_scene.dart';
import 'fireworks_scene.dart';
import 'moon_goddess_scene.dart';
import 'new_scenes.dart';
import 'golden_dragon_scene.dart';
import 'lotus_bloom_scene.dart';
import 'meteor_shower_scene.dart';
import 'painted_gift_scene.dart';
import 'rainbow_wish_scene.dart';
import 'snowfall_scene.dart';
import 'vap_vector_scenes.dart';
import 'vap_vector_scenes_wave2.dart';
import 'yyeva_small_scenes.dart';
import '../procedural/procedural_registry.dart';
import '../procedural/procedural_types.dart';

/// Registry of the painted (tier-4) gift scenes.
///
/// A painted scene is *self-contained*: it needs no bundle asset, no download
/// and no tier negotiation, so it is also the guaranteed low-tier fallback for
/// its gift — the effect can never degrade to a white screen.
///
/// Lookup order in `gift_effect_host._buildOverlay`:
///   1. reduced motion      → calm banner
///   2. video tier ready    → GiftVideoEffect
///   3. **painted**         → PaintedGiftPlayer   (this file)
///   4. full-effect painted → ChangEEffect
///   5. legacy 3D sprite    → Gift3dPlayer (disabled, see gift3d_player.dart)
///   6. everything else     → small burst overlay
///
/// v3.4.0 registers **all eleven** catalog gifts: the five new tier-4 gifts plus
/// the six that previously shipped as plastic-looking WebP sprites. Their codes
/// are a permanent data contract, so only the renderer changed.
///
/// Adding a gift: append its scene to [_scenes] and add the same `code` to
/// `GIFT_SEED` on the backend. Nothing else needs to change.
/// The artwork-based scenes (see art_scenes.dart).
abstract final class ArtGiftScenes {
  static const List<PaintedGiftScene> all = <PaintedGiftScene>[
    ChangEArtScene(),
    PhoenixArtScene(),
  ];
}

abstract final class PaintedGiftAssets {
  /// Gift code → scene. Codes must match the backend catalog exactly; changing
  /// one after release would orphan the gift's history (see the handover guide).
  static final Map<String, PaintedGiftScene> _scenes = <String, PaintedGiftScene>{
    // ---- v3.4.0 tier-4 painted gifts
    'hoasen': const LotusBloomScene(),
    'saobang': const MeteorShowerScene(),
    'cauvong': const RainbowWishScene(),
    'tuyet': const SnowfallScene(),
    // `rongvang` is a RELEASED gift (599 diamonds). It briefly lost its scene when
    // the cinematic wave rewrote this map: no new class claimed the code, so the
    // gift silently degraded to a generic burst. Restored explicitly here.
    'rongvang': const GoldenDragonScene(),
    // ---- v3.3.0 gifts, re-rendered: same codes, hand-drawn effects
    for (final scene in ClassicGiftScenes.all) scene.code: scene,
    // ---- v3.5.0 gifts: real 3D (perspective + back-face culling + depth
    // sorting + Phong shading). They share the PaintedGiftScene interface, so
    // the host dispatches them exactly like painted scenes.
    for (final scene in Gift3dScenes.all) scene.code: scene,
    // ---- v3.6.0 second wave: five more 3D gifts with distinct visual
    // languages (a cut diamond, an assembled crown, a flying rocket, a lit
    // globe, a black hole).
    for (final scene in Gift3dScenes2.all) scene.code: scene,
    // ---- v3.7.0 cinematic gifts (LAST on purpose) -------------------
    // Dart map literals keep the last value for a duplicate key, and
    // `hangnga` / `phuonghoang` exist both as legacy painted scenes and
    // as the new choreographed ones. Registering cinematic last makes
    // the new versions win without deleting the old files.
    for (final scene in CinematicGiftScenes.all) scene.code: scene,
    // ---- v3.7.1 artwork-based scenes (very last => highest priority) -----
    // These animate the painted illustrations that already ship in the
    // bundle. A real illustration plus motion beats any procedurally drawn
    // figure, which is why they override the code-drawn versions above.
    for (final scene in ArtGiftScenes.all) scene.code: scene,
    // ---- v3.8.0 detail pass (very last => wins) --------------------
    // These rebuild the five original 3D gifts from real modelling
    // primitives (lathe/bevel/tube/gear) with hundreds of small parts,
    // which is what the earlier flat versions were missing.
    for (final scene in Gift3dDetailScenes.all) scene.code: scene,
    // ---- v3.8.0 detail pass, wave 2 (last => wins) ------------------
    // Diamond (58-facet cut), crown (band+filigree+gems+pearls), rocket
    // (nose+body+bell+fins+plume), globe (4-octave continents + clouds +
    // night lights + moon), black hole (3-band disk + lensing + jets).
    for (final scene in Gift3dDetailScenes2.all) scene.code: scene,
    // ---- v3.8.0 brand new animated gifts ----------------------------
    // muavu / bienthung / thanhlau / phuongbay / tinhtoi: three-layer
    // cinematic scenes built on the cinematic kit.
    for (final scene in NewGiftScenes.all) scene.code: scene,
    // ---- v5.0.1 the VIP gift, modelled in real 3D (LAST => wins) ----
    // `hangnga` previously resolved to `ChangEArtScene` (the shipped
    // illustration with a warp mesh). This is a genuine 3D body: lathed gown,
    // swept sash, tube sleeves and hair, lotus base, jade rabbit, rising
    // lanterns, orbiting perspective camera — the one gift priced to deserve it.
    'hangnga': const ChangE3dScene(),
    // ---- v5.1.0 three catalogue gifts, drawn from scratch (LAST => wins) ----
    //
    // These are new *codes*, not replacements, so nothing above is shadowed.
    // They exist because the PAG pipeline the client asked for needs After
    // Effects to author a `.pag`, and this repo has no AE, no `.pag` toolchain
    // and no `pag_flutter` (which has no web target while this app ships web).
    // A painted scene is the same renderer family the catalogue already trusts,
    // so these gifts ship now, on every platform, at zero download cost.
    //
    // Each one is built for its own timing, not a template: see the class docs.
    'hangngamua': const MoonGoddessScene(),
    'phaohoa': const FireworksScene(),
    // v5.1.1 — rebuilt to the second brief: the terraced-daylight version read
    // as "drawing", not "cinema". This one is the sunset→night story with the
    // couple on the rock. The old file stays registered nowhere but is kept in
    // the tree (upgrade-in-place; no file deletion).
    'canhdong': const CountrysideCoupleScene(),
  };

  /// Fallbacks for the pre-rendered catalogue gifts.
  ///
  /// These live in a map of their own rather than in [_scenes] on purpose: a
  /// `video_*` gift must keep its code pointing at the clip when the clip is
  /// ready, so it can only reach a procedural scene through the explicit
  /// [videoFallbackFor] lookup below. That keeps "the painted registry" and
  /// "the procedural renderer" from ever disagreeing about what a code means.
  static Map<String, PaintedGiftScene>? _videoFallbacks;

  /// The procedural or transparent YYEVA/VAP vector scene to draw when a catalogue
  /// gift's video is unavailable (or on Web / low-tier / live preview).
  static PaintedGiftScene? videoFallbackFor(String code) {
    final key = _normalise(code);
    final vapVector = YyevaSmallGiftScenes.byCode[key] ??
        VapVectorGiftScenes.byCode[key] ??
        VapVectorGiftScenesWave2.byCode[key];
    if (vapVector != null) return vapVector;
    _videoFallbacks ??= ProceduralGifts.videoFallbacks;
    return _videoFallbacks![key];
  }

  /// All registered scenes, in catalog order (used by `/dev/gift` preview).
  static List<PaintedGiftScene> get all => List<PaintedGiftScene>.unmodifiable(
        <PaintedGiftScene>[
          ..._scenes.values,
          ...YyevaSmallGiftScenes.all,
          ...VapVectorGiftScenes.all,
          ...VapVectorGiftScenesWave2.all,
          ...ProceduralGifts.scenes.values,
          ...?_videoFallbacks?.values,
        ],
      );

  /// Codes the shop still sells. Everything else is dead, even if a scene for it
  /// is still registered below (the old catalogue is kept for history/preview but
  /// is no longer reachable from a real gift event).
  ///
  /// v4.0.0: every gift is now a pre-rendered MP4, so this list is EMPTY — there
  /// are no code-painted gifts on sale. It is kept as the single place to add a
  /// code back if a painted fallback is ever reintroduced.
  static const Set<String> _sellable = <String>{};

  static Map<String, PaintedGiftScene>? _procedural;

  static Map<String, PaintedGiftScene> get _procScenes =>
      _procedural ??= ProceduralGifts.scenes;

  static PaintedGiftScene? sceneFor(String code) {
    final key = _normalise(code);
    if (_sellable.isNotEmpty && !_sellable.contains(key)) return null;
    return _scenes[key] ?? _procScenes[key];
  }

  static bool has(String code) {
    final key = _normalise(code);
    if (_sellable.isNotEmpty && !_sellable.contains(key)) return false;
    return _scenes.containsKey(key) || _procScenes.containsKey(key);
  }

  /// The effect string the backend sends can also address a scene, so a gift can
  /// be re-skinned server-side without an app release as long as the effect name
  /// matches (e.g. `effect: "painted_lotus_bloom"`).
  static PaintedGiftScene? sceneForEffect(String effect) {
    final e = effect.toLowerCase().trim();
    for (final scene in _scenes.values) {
      final code = scene.code;
      if (e != 'painted_$code' && e != 'painted_${_snake(code)}') continue;
      // Same allow-list as `sceneFor`: an effect name can only resolve to a gift
      // that is actually on sale.
      if (_sellable.isNotEmpty && !_sellable.contains(_normalise(code))) return null;
      return scene;
    }
    // Procedural scenes answer to `procedural_<code>`; the snake_case aliases
    // cover the ones the backend writes that way.
    final aliased = ProceduralGifts.effectAliases[e];
    if (aliased != null) {
      final scene = _procScenes[aliased];
      if (scene != null) return scene;
    }
    for (final scene in _procScenes.values) {
      if (e == 'procedural_${scene.code}') return scene;
    }
    return null;
  }

  /// Resolves a [GiftEvent] to a scene by code first, then by effect name.
  static PaintedGiftScene? resolve(GiftEvent event) =>
      sceneFor(event.gift.code) ?? sceneForEffect(event.gift.effect);

  /// Resolves with the combo count already applied.
  ///
  /// A procedural scene escalates with `count`; a legacy painter scene ignores
  /// it. Doing the escalation here (rather than in `PaintedGiftPlayer`) means
  /// the goldens that paint a scene directly never see a mutable value.
  /// [allowVideoFallback] is false while the host is still waiting for a clip.
  ///
  /// A full procedural scene takes a few hundred milliseconds to read; starting
  /// one and swapping it for the MP4 once the file resolves would flash twice
  /// and burn frames on an effect the viewer never sees. The host passes false
  /// during `videoPending` and true once the resolve has failed, so the
  /// fallback only starts when it is actually the renderer for this gift.
  static PaintedGiftScene? resolveForEvent(
    GiftEvent event,
    int comboCount, {
    bool allowVideoFallback = true,
  }) {
    final base = resolve(event) ??
        (allowVideoFallback ? videoFallbackFor(event.gift.code) : null);
    if (base is ProceduralGiftScene) return base.withCombo(comboCount);
    return base;
  }

  static String _normalise(String code) => code.toLowerCase().trim();

  /// `rongvang` → `rong_vang`, `hoasen` → `hoa_sen`. Only used to accept the
  /// snake_case effect names (`painted_hoa_sen`) as aliases.
  static String _snake(String code) {
    switch (code) {
      case 'hoasen':
        return 'hoa_sen';
      case 'saobang':
        return 'sao_bang';
      case 'cauvong':
        return 'cau_vong';
      case 'tuyet':
        return 'tuyet';
      case 'rongvang':
        return 'rong_vang';
      default:
        return code;
    }
  }
}
