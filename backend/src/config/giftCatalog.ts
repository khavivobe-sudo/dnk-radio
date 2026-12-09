/**
 * DNK Radio v8.3 — the 6 official gifts (contract: gift-contract.md).
 * Price is in "xu" == diamonds (1 diamond == 1 xu); DB columns keep their names.
 * Numbers here must match apps/mobile/lib/features/gift/gift_config.dart.
 */

export type GiftRenderType = 'COMBO_TOAST' | 'MINI_ANIMATION' | 'FULLSCREEN_ALPHA_VFX' | 'ULTIMATE_VIP_VFX';

export interface GiftCatalogEntry {
  id: string;
  name: string;
  price: number;
  renderType: GiftRenderType;
  durationMs: number;
  priority: number;
  audioVolume: number;
  rarity: 'common' | 'rare' | 'epic' | 'legendary';
  emoji: string;
  sortOrder: number;
  description: string;
  iconAsset: string;
  audioAsset: string;
}

const entry = (
  e: Omit<GiftCatalogEntry, 'iconAsset' | 'audioAsset'>,
): GiftCatalogEntry => ({
  ...e,
  iconAsset: `assets/gifts/icons/${e.id}.png`,
  audioAsset: `assets/gifts/audio/${e.id}.m4a`,
});

export const GIFT_CATALOG: readonly GiftCatalogEntry[] = Object.freeze([
  entry({ id: 'gift_flower', name: 'Bông Hoa', price: 1, renderType: 'COMBO_TOAST', durationMs: 3000, priority: 1, audioVolume: 0.3, rarity: 'common', emoji: '🌸', sortOrder: 1, description: 'Bông hoa nhỏ xinh, thả combo liên hoàn.' }),
  entry({ id: 'gift_bicycle', name: 'Xe Đạp', price: 10, renderType: 'MINI_ANIMATION', durationMs: 5000, priority: 2, audioVolume: 0.4, rarity: 'rare', emoji: '🚲', sortOrder: 2, description: 'Chiếc xe đạp dạo quanh phố hoàng hôn đầy hoa.' }),
  entry({ id: 'gift_forever_together', name: 'Mãi Mãi Bên Nhau', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 7800, priority: 3, audioVolume: 0.5, rarity: 'rare', emoji: '💞', sortOrder: 3, description: 'Đồi gió lộng hoàng hôn — khoảnh khắc tựa vai nhau giữa ngàn hoa bay.' }),
  entry({ id: 'gift_fireworks', name: 'Pháo Bông', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 8500, priority: 4, audioVolume: 0.5, rarity: 'rare', emoji: '🎆', sortOrder: 4, description: 'Đếm ngược 3 · 2 · 1 trên bầu trời Sài Gòn rực rỡ pháo hoa bên Landmark 81, Bitexco và cầu Ba Son.' }),
  entry({ id: 'gift_countryside_couple', name: 'Bình Yên Đồng Quê', price: 200, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 8000, priority: 5, audioVolume: 0.55, rarity: 'epic', emoji: '🌾', sortOrder: 5, description: 'Cặp đôi bình yên giữa đồng quê.' }),
  entry({ id: 'gift_campfire_meteor_vip', name: 'Vũ Điệu Sao Băng (VIP)', price: 1000, renderType: 'ULTIMATE_VIP_VFX', durationMs: 12000, priority: 10, audioVolume: 0.65, rarity: 'legendary', emoji: '🌠', sortOrder: 6, description: 'Lửa trại và mưa sao băng — món quà VIP tối thượng.' }),
]);

export const GIFT_IDS: readonly string[] = Object.freeze(GIFT_CATALOG.map((g) => g.id));

export function getGift(id: string): GiftCatalogEntry | undefined {
  return GIFT_CATALOG.find((g) => g.id === id);
}

export function isValidGiftId(id: unknown): id is string {
  return typeof id === 'string' && GIFT_IDS.includes(id);
}

/** Shared tunables (same numbers on the mobile side). */
export const COMBO_WINDOW_MS = 3500;
export const MAX_CONCURRENT_TOAST_SLOTS = 2;
export const HOST_REVENUE_SHARE_RATIO = 0.7;
export const VFX_FADE_IN_MS = 500;
export const VFX_FADE_OUT_MS = 800;
export const SHADER_LUMA_THRESHOLD = 0.07;
export const SHADER_SOFTNESS = 0.2;
export const SHADER_VIGNETTE_RADIUS = 0.76;
export const MAX_AUDIO_GAIN_DURING_VOICE = 0.65;

/** Effective combo window; tests may shorten it via GIFT_COMBO_WINDOW_MS. */
export function comboWindowMs(): number {
  const raw = Number(process.env.GIFT_COMBO_WINDOW_MS);
  return Number.isFinite(raw) && raw > 0 ? raw : COMBO_WINDOW_MS;
}
