/// DNK Radio v8.8 gift catalog — 20 official gifts across 4 tiers + shared tunables.
/// Mirrors `backend/src/config/giftCatalog.ts` (same numbers).
library;

import '../../core/models/models.dart';

const int kComboWindowMs = 3500;
const int kMaxConcurrentToastSlots = 2;
const double kHostRevenueShareRatio = 0.70;
const int kVfxFadeInMs = 500;
const int kVfxFadeOutMs = 800;
const double kShaderLumaThreshold = 0.07;
const double kShaderSoftness = 0.20;
const double kShaderVignetteRadius = 0.76;
const double kMaxAudioGainDuringVoice = 0.65;
const String kGiftAudioExtension = 'm4a';

/// Relative asset path (inside `assets/`) for a gift's compressed AAC-LC track.
String giftAudioAssetPath(String giftId) =>
    'gifts/audio/$giftId.$kGiftAudioExtension';

/// Render types.
const String kRenderComboToast = 'COMBO_TOAST';
const String kRenderMini = 'MINI_ANIMATION';
const String kRenderFullscreen = 'FULLSCREEN_ALPHA_VFX';
const String kRenderUltimate = 'ULTIMATE_VIP_VFX';

const String kGiftFlower = 'gift_flower';
const String kGiftBicycle = 'gift_bicycle';
const String kGiftForeverTogether = 'gift_forever_together';
const String kGiftFireworks = 'gift_fireworks';
const String kGiftRaindrop = 'gift_raindrop';
const String kGiftPhinCoffee = 'gift_phin_coffee';
const String kGiftDewRose = 'gift_dew_rose';
const String kGiftFireflyLamp = 'gift_firefly_lamp';
const String kGiftMusicBox = 'gift_music_box';
const String kGiftRainUmbrella = 'gift_rain_umbrella';
const String kGiftPaperCrane = 'gift_paper_crane';
const String kGiftHoianLantern = 'gift_hoian_lantern';
const String kGiftDalatFireflies = 'gift_dalat_fireflies';
const String kGiftDongsonDrum = 'gift_dongson_drum';
const String kGiftBiolumCamp = 'gift_biolum_camp';
const String kGiftCloudTrain = 'gift_cloud_train';
const String kGiftCountryside = 'gift_countryside_couple';
const String kGiftAuroraSymphony = 'gift_aurora_symphony';
const String kGiftGalaxyWedding = 'gift_galaxy_wedding';
const String kGiftMeteorVip = 'gift_campfire_meteor_vip';

/// Combo Evolution milestones for Tier 1/2 rapid taps (x9, x66, x99, x520).
const List<int> kComboEvolutionMilestones = <int>[9, 66, 99, 520];

const List<GiftDef> kGiftCatalog = <GiftDef>[
  GiftDef(
    code: kGiftFlower,
    name: 'Bông Hoa',
    diamonds: 1,
    emoji: '🌸',
    rarity: 'common',
    renderType: kRenderComboToast,
    durationMs: 3000,
    priority: 1,
    audioVolume: 0.30,
  ),
  GiftDef(
    code: kGiftBicycle,
    name: 'Xe Đạp',
    diamonds: 10,
    emoji: '🚲',
    rarity: 'rare',
    renderType: kRenderMini,
    durationMs: 5000,
    priority: 2,
    audioVolume: 0.40,
  ),
  GiftDef(
    code: kGiftForeverTogether,
    name: 'Mãi Mãi Bên Nhau',
    diamonds: 10,
    emoji: '💞',
    rarity: 'rare',
    renderType: kRenderFullscreen,
    durationMs: 7800,
    priority: 3,
    audioVolume: 0.50,
  ),
  GiftDef(
    code: kGiftFireworks,
    name: 'Pháo Bông',
    diamonds: 10,
    emoji: '🎆',
    rarity: 'rare',
    renderType: kRenderFullscreen,
    durationMs: 8500,
    priority: 4,
    audioVolume: 0.50,
  ),
  GiftDef(
    code: kGiftRaindrop,
    name: 'Giọt Mưa Đêm',
    diamonds: 10,
    emoji: '💧',
    rarity: 'common',
    renderType: kRenderMini,
    durationMs: 2400,
    priority: 1,
    audioVolume: 0.30,
  ),
  GiftDef(
    code: kGiftPhinCoffee,
    name: 'Tách Cà Phê Phin',
    diamonds: 10,
    emoji: '☕',
    rarity: 'common',
    renderType: kRenderMini,
    durationMs: 2600,
    priority: 1,
    audioVolume: 0.32,
  ),
  GiftDef(
    code: kGiftDewRose,
    name: 'Đóa Hồng Sương',
    diamonds: 10,
    emoji: '🌹',
    rarity: 'common',
    renderType: kRenderMini,
    durationMs: 2800,
    priority: 1,
    audioVolume: 0.32,
  ),
  GiftDef(
    code: kGiftFireflyLamp,
    name: 'Đèn Đom Đóm',
    diamonds: 10,
    emoji: '✨',
    rarity: 'common',
    renderType: kRenderMini,
    durationMs: 3000,
    priority: 2,
    audioVolume: 0.35,
  ),
  GiftDef(
    code: kGiftMusicBox,
    name: 'Hộp Nhạc Ký Ức',
    diamonds: 10,
    emoji: '🎵',
    rarity: 'rare',
    renderType: kRenderMini,
    durationMs: 4000,
    priority: 2,
    audioVolume: 0.40,
  ),
  GiftDef(
    code: kGiftRainUmbrella,
    name: 'Dưới Tán Ô Mưa Phố Đêm',
    diamonds: 10,
    emoji: '☂️',
    rarity: 'rare',
    renderType: kRenderFullscreen,
    durationMs: 4500,
    priority: 3,
    audioVolume: 0.42,
  ),
  GiftDef(
    code: kGiftPaperCrane,
    name: 'Bức Thư Tình Gấp Hạc',
    diamonds: 10,
    emoji: '🕊️',
    rarity: 'rare',
    renderType: kRenderMini,
    durationMs: 4200,
    priority: 2,
    audioVolume: 0.40,
  ),
  GiftDef(
    code: kGiftHoianLantern,
    name: 'Thuyền Hoa Đăng Đêm Hội An',
    diamonds: 10,
    emoji: '🏮',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 6500,
    priority: 4,
    audioVolume: 0.50,
  ),
  GiftDef(
    code: kGiftDalatFireflies,
    name: 'Vũ Điệu Đom Đóm Sương Đà Lạt',
    diamonds: 10,
    emoji: '🦋',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 7000,
    priority: 5,
    audioVolume: 0.52,
  ),
  GiftDef(
    code: kGiftDongsonDrum,
    name: 'Trống Đồng Đông Sơn',
    diamonds: 10,
    emoji: '🥁',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 7500,
    priority: 5,
    audioVolume: 0.55,
  ),
  GiftDef(
    code: kGiftBiolumCamp,
    name: 'Đêm Biển Phát Quang & Lửa Trại Đôi',
    diamonds: 10,
    emoji: '🏕️',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 8000,
    priority: 6,
    audioVolume: 0.55,
  ),
  GiftDef(
    code: kGiftCloudTrain,
    name: 'Chuyến Tàu Đêm Xuyên Mây',
    diamonds: 10,
    emoji: '🚂',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 9000,
    priority: 7,
    audioVolume: 0.58,
  ),
  GiftDef(
    code: kGiftCountryside,
    name: 'Bình Yên Đồng Quê',
    diamonds: 200,
    emoji: '🌾',
    rarity: 'epic',
    renderType: kRenderFullscreen,
    durationMs: 8000,
    priority: 5,
    audioVolume: 0.55,
  ),
  GiftDef(
    code: kGiftAuroraSymphony,
    name: 'Bản Giao Hưởng Cực Quang 1314',
    diamonds: 500,
    emoji: '🌌',
    rarity: 'legendary',
    renderType: kRenderUltimate,
    durationMs: 8500,
    priority: 9,
    audioVolume: 0.62,
  ),
  GiftDef(
    code: kGiftGalaxyWedding,
    name: 'Hôn Lễ Ngân Hà',
    diamonds: 500,
    emoji: '🏰',
    rarity: 'legendary',
    renderType: kRenderUltimate,
    durationMs: 12000,
    priority: 10,
    audioVolume: 0.65,
  ),
  GiftDef(
    code: kGiftMeteorVip,
    name: 'Vũ Điệu Sao Băng (VIP)',
    diamonds: 1000,
    emoji: '🌠',
    rarity: 'legendary',
    renderType: kRenderUltimate,
    durationMs: 12000,
    priority: 10,
    audioVolume: 0.65,
  ),
];

const List<String> kGiftIds = <String>[
  kGiftFlower,
  kGiftBicycle,
  kGiftForeverTogether,
  kGiftFireworks,
  kGiftRaindrop,
  kGiftPhinCoffee,
  kGiftDewRose,
  kGiftFireflyLamp,
  kGiftMusicBox,
  kGiftRainUmbrella,
  kGiftPaperCrane,
  kGiftHoianLantern,
  kGiftDalatFireflies,
  kGiftDongsonDrum,
  kGiftBiolumCamp,
  kGiftCloudTrain,
  kGiftCountryside,
  kGiftAuroraSymphony,
  kGiftGalaxyWedding,
  kGiftMeteorVip,
];

/// Config lookup; null for any id that is not one of the 20 official gifts.
GiftDef? giftById(String id) {
  for (final g in kGiftCatalog) {
    if (g.code == id) return g;
  }
  return null;
}

bool isVipGift(String id) =>
    id == kGiftMeteorVip || id == kGiftAuroraSymphony || id == kGiftGalaxyWedding;

/// Psychological tier (1..4) for drawer tabs & combo-evolution eligibility.
int giftTierOf(String id) {
  switch (id) {
    case kGiftFlower:
    case kGiftRaindrop:
    case kGiftPhinCoffee:
    case kGiftDewRose:
    case kGiftFireflyLamp:
    case kGiftFireworks:
      return 1;
    case kGiftBicycle:
    case kGiftForeverTogether:
    case kGiftMusicBox:
    case kGiftRainUmbrella:
    case kGiftPaperCrane:
      return 2;
    case kGiftHoianLantern:
    case kGiftDalatFireflies:
    case kGiftDongsonDrum:
    case kGiftBiolumCamp:
    case kGiftCloudTrain:
    case kGiftCountryside:
      return 3;
    case kGiftAuroraSymphony:
    case kGiftGalaxyWedding:
    case kGiftMeteorVip:
      return 4;
    default:
      return 1;
  }
}

/// Overlays a (possibly partial) server gift with the authoritative local
/// config so timing/audio never depend on a stale backend.
GiftDef resolveGift(GiftDef raw) {
  final base = giftById(raw.code);
  if (base == null) return raw;
  return GiftDef(
    code: base.code,
    name: raw.name.isNotEmpty ? raw.name : base.name,
    diamonds: raw.diamonds > 0 ? raw.diamonds : base.diamonds,
    emoji: base.emoji,
    rarity: base.rarity,
    renderType: base.renderType,
    durationMs: base.durationMs,
    priority: base.priority,
    audioVolume: base.audioVolume,
  );
}
