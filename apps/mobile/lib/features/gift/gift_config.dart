/// DNK Radio v8.2 gift catalog — the 6 official gifts + shared tunables.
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
const String kGiftCountryside = 'gift_countryside_couple';
const String kGiftMeteorVip = 'gift_campfire_meteor_vip';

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
  kGiftCountryside,
  kGiftMeteorVip,
];

/// Config lookup; null for any id that is not one of the 6 official gifts.
GiftDef? giftById(String id) {
  for (final g in kGiftCatalog) {
    if (g.code == id) return g;
  }
  return null;
}

bool isVipGift(String id) => id == kGiftMeteorVip;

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
