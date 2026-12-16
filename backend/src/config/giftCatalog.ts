/**
 * DNK Radio v8.8 — 20 official gifts across 4 psychological tiers + 7 cinematic storyboards.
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
  entry({ id: 'gift_raindrop', name: 'Giọt Mưa Đêm', price: 10, renderType: 'MINI_ANIMATION', durationMs: 2400, priority: 1, audioVolume: 0.3, rarity: 'common', emoji: '💧', sortOrder: 5, description: 'Giọt mưa đêm khuya gợn sóng ánh trăng quanh ghế mic.' }),
  entry({ id: 'gift_phin_coffee', name: 'Tách Cà Phê Phin', price: 10, renderType: 'MINI_ANIMATION', durationMs: 2600, priority: 1, audioVolume: 0.32, rarity: 'common', emoji: '☕', sortOrder: 6, description: 'Tách cà phê phin Sài Gòn ấm áp khói tỏa giữa đêm tâm sự.' }),
  entry({ id: 'gift_dew_rose', name: 'Đóa Hồng Sương', price: 10, renderType: 'MINI_ANIMATION', durationMs: 2800, priority: 1, audioVolume: 0.32, rarity: 'common', emoji: '🌹', sortOrder: 7, description: 'Đóa hồng nhung đọng sương đêm, bung cánh khi chạm combo x99.' }),
  entry({ id: 'gift_firefly_lamp', name: 'Đèn Đom Đóm', price: 10, renderType: 'MINI_ANIMATION', durationMs: 3000, priority: 2, audioVolume: 0.35, rarity: 'common', emoji: '✨', sortOrder: 8, description: 'Chiếc đèn thủy tinh thắp sáng hàng chục đom đóm vàng chanh.' }),
  entry({ id: 'gift_music_box', name: 'Hộp Nhạc Ký Ức', price: 10, renderType: 'MINI_ANIMATION', durationMs: 4000, priority: 2, audioVolume: 0.4, rarity: 'rare', emoji: '🎵', sortOrder: 9, description: 'Hộp nhạc cổ điển ngân vang giai điệu kỷ niệm êm đềm.' }),
  entry({ id: 'gift_rain_umbrella', name: 'Dưới Tán Ô Mưa Phố Đêm', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 4500, priority: 3, audioVolume: 0.42, rarity: 'rare', emoji: '☂️', sortOrder: 10, description: 'Tán ô trong suốt viền đèn vàng ấm mở bung che mưa cho hai tâm hồn đồng điệu.' }),
  entry({ id: 'gift_paper_crane', name: 'Bức Thư Tình Gấp Hạc', price: 10, renderType: 'MINI_ANIMATION', durationMs: 4200, priority: 2, audioVolume: 0.4, rarity: 'rare', emoji: '🕊️', sortOrder: 11, description: 'Bức thư tình gấp thành hạc giấy phát sáng gửi lời nhắn dịu dàng.' }),
  entry({ id: 'gift_hoian_lantern', name: 'Thuyền Hoa Đăng Đêm Hội An', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 6500, priority: 4, audioVolume: 0.5, rarity: 'epic', emoji: '🏮', sortOrder: 12, description: 'Thuyền gỗ chở đóa sen thủy tinh trên sông Hoài, phóng trăm hoa đăng bay lên trời.' }),
  entry({ id: 'gift_dalat_fireflies', name: 'Vũ Điệu Đom Đóm Sương Đà Lạt', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 7000, priority: 5, audioVolume: 0.52, rarity: 'epic', emoji: '🦋', sortOrder: 13, description: 'Luồng sáng trăng xuyên tán thông Đà Lạt, đom đóm tụ thành bướm sáng ghép tròn đôi vầng trăng.' }),
  entry({ id: 'gift_dongson_drum', name: 'Trống Đồng Đông Sơn', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 7500, priority: 5, audioVolume: 0.55, rarity: 'epic', emoji: '🥁', sortOrder: 14, description: 'Hào khí Đông Sơn với mặt trống đồng 12 tia mặt trời và chim Lạc bay lên.' }),
  entry({ id: 'gift_biolum_camp', name: 'Đêm Biển Phát Quang & Lửa Trại Đôi', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 8000, priority: 6, audioVolume: 0.55, rarity: 'epic', emoji: '🏕️', sortOrder: 15, description: 'Sóng xanh phát quang sinh học hòa cùng lửa trại tinh thể ấm áp và lều fairy-light đôi.' }),
  entry({ id: 'gift_cloud_train', name: 'Chuyến Tàu Đêm Xuyên Mây', price: 10, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 9000, priority: 7, audioVolume: 0.58, rarity: 'epic', emoji: '🚂', sortOrder: 16, description: 'Vé tàu cổ điển bấm lỗ đưa tàu thủy tinh nhả bụi sao lướt qua biển mây tím hoàng hôn.' }),
  entry({ id: 'gift_countryside_couple', name: 'Bình Yên Đồng Quê', price: 200, renderType: 'FULLSCREEN_ALPHA_VFX', durationMs: 8000, priority: 5, audioVolume: 0.55, rarity: 'epic', emoji: '🌾', sortOrder: 17, description: 'Cặp đôi bình yên giữa đồng quê.' }),
  entry({ id: 'gift_aurora_symphony', name: 'Bản Giao Hưởng Cực Quang 1314', price: 500, renderType: 'ULTIMATE_VIP_VFX', durationMs: 8500, priority: 9, audioVolume: 0.62, rarity: 'legendary', emoji: '🌌', sortOrder: 18, description: 'Siêu phẩm không gian nối tia sáng Bézier từ 2 ghế mic giữa Bắc Cực Quang & hào quang 30s.' }),
  entry({ id: 'gift_galaxy_wedding', name: 'Hôn Lễ Ngân Hà', price: 500, renderType: 'ULTIMATE_VIP_VFX', durationMs: 12000, priority: 10, audioVolume: 0.65, rarity: 'legendary', emoji: '🏰', sortOrder: 19, description: 'Cổng hoàng đạo, đôi thiên nga kéo cỗ xe pha lê trước lâu đài thủy tinh & Banner Toàn Server.' }),
  entry({ id: 'gift_campfire_meteor_vip', name: 'Vũ Điệu Sao Băng (VIP)', price: 1000, renderType: 'ULTIMATE_VIP_VFX', durationMs: 12000, priority: 10, audioVolume: 0.65, rarity: 'legendary', emoji: '🌠', sortOrder: 20, description: 'Lửa trại và mưa sao băng — món quà VIP tối thượng.' }),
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
