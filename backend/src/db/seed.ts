/**
 * Idempotent seed — REAL DATA ONLY.
 *
 * A fresh database gets exactly:
 *  - the 2 superadmins (thuyduy, chubosua) with unlimited diamonds + ghost mode;
 *    the password hash is regenerated whenever the env password changed;
 *  - the gift catalog (7 items) including the legendary `hangnga`.
 *
 * No demo users, rooms, posts, follows, likes, comments, messages or fake
 * counters are created. Live lists / leaderboard / feed start empty and only
 * ever contain real user activity.
 */
import { existsSync, statSync } from 'node:fs';
import path from 'node:path';
import type { Config } from '../config.ts';
import type { Db } from './types.ts';
import { nowMs } from '../lib/clock.ts';
import { GIFT_ASSETS_URL_PREFIX } from '../lib/shapes.ts';
import { uuid } from '../lib/ids.ts';
import { hashPassword, verifyPassword } from '../lib/password.ts';
import { logger } from '../lib/logger.ts';

function statGiftAssetBytes(fileName: string, fallbackBytes: number): number {
  for (const rel of [
    path.resolve(process.cwd(), '..', 'gift-assets', fileName),
    path.resolve(process.cwd(), 'gift-assets', fileName),
    path.resolve(process.cwd(), '..', 'apps', 'mobile', 'assets', 'gift-video', fileName),
  ]) {
    if (existsSync(rel)) {
      try {
        const size = statSync(rel).size;
        if (size > 0) return size;
      } catch {
        // fallback below
      }
    }
  }
  return fallbackBytes;
}

export interface SeedSummary {
  admins: string[];
  adminPasswordsUpdated: string[];
  gifts: number;
  giftAssetTiers: number;
}

interface GiftSeed {
  code: string;
  name: string;
  description: string;
  diamonds: number;
  emoji: string;
  effect: string;
  soundUrl: string | null;
  rarity: string;
  durationMs: number;
  sortOrder: number;
  /**
   * Optional server-driven render assets (contract PROMPT §3.4).
   *
   * `video` tiers point at `/gift-assets/<file>` served by app.ts from
   * `01-source/app/assets/gift-video/`. The files are NOT shipped yet (see the
   * README there) — the app is expected to fall back to `puppet` when a
   * download fails, which is exactly why `low` is always `puppet`.
   */
  assetTiers?: GiftAssetTierSeed[];
}

interface GiftAssetTierSeed {
  tier: 'high' | 'mid' | 'low';
  renderer: 'video' | 'puppet';
  /** File name inside the `/gift-assets/` static root (null for puppet). */
  videoFile?: string | null;
  /** Detachable audio track file name (null for puppet). */
  audioFile?: string | null;
  bytes?: number | null;
  width?: number | null;
  height?: number | null;
  fps?: number | null;
}

export const GIFT_SEED: GiftSeed[] = [
  // =========================================================================
  // v6.3 — SMALL TIER (COMBO LADDER — 1..99 Diamonds, 3.0–4.5s, 24 FPS YYEVA)
  //
  // High-frequency gifts routed through the client Light Channel + Horizontal
  // Combo Banner (`×2, ×10, ×99`). `rarity: 'common' | 'rare'` intentionally
  // bypasses the room fullscreen rate limiter so viewers can tap rapid combos!
  // =========================================================================
  {
    code: 'hoahong',
    name: 'Bông Hồng Đỏ',
    description: 'Bông hồng nhung đỏ nở rộ kèm cánh hoa và tia sáng lấp lánh, hỗ trợ thả combo liên hoàn.',
    diamonds: 1,
    emoji: '🌹',
    effect: 'video_hoahong',
    soundUrl: null,
    rarity: 'common',
    durationMs: 3000,
    sortOrder: 93,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'hoahong_1080.mp4', audioFile: null, bytes: 151402, width: 1024, height: 512, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'hoahong_720.mp4', audioFile: null, bytes: 70961, width: 768, height: 384, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'timbay',
    name: 'Chùm Tim Bay',
    description: 'Chùm tim hồng phát sáng bung tỏa kèm tia tim nhỏ bay theo nhịp combo ×10 / ×99.',
    diamonds: 10,
    emoji: '💕',
    effect: 'video_timbay',
    soundUrl: null,
    rarity: 'common',
    durationMs: 3500,
    sortOrder: 94,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'timbay_1080.mp4', audioFile: null, bytes: 245747, width: 1024, height: 512, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'timbay_720.mp4', audioFile: null, bytes: 123754, width: 768, height: 384, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'bongbay_tinhyeu',
    name: 'Bóng Bay Tình Yêu',
    description: 'Chùm bóng bay pastel hồng-vàng-xanh đung đưa trong vùng an toàn Safe Zone.',
    diamonds: 29,
    emoji: '🎈',
    effect: 'video_bongbay_tinhyeu',
    soundUrl: null,
    rarity: 'rare',
    durationMs: 4000,
    sortOrder: 95,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'bongbay_tinhyeu_1080.mp4', audioFile: null, bytes: 111056, width: 1024, height: 512, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'bongbay_tinhyeu_720.mp4', audioFile: null, bytes: 69588, width: 768, height: 384, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'hopnhan_nho',
    name: 'Hộp Nhẫn Lấp Lánh',
    description: 'Hộp nhung bật nắp hé lộ chiếc nhẫn kim cương tỏa sáng lấp lánh không che khung chat.',
    diamonds: 99,
    emoji: '💎',
    effect: 'video_hopnhan_nho',
    soundUrl: null,
    rarity: 'rare',
    durationMs: 4500,
    sortOrder: 96,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'hopnhan_nho_1080.mp4', audioFile: null, bytes: 184208, width: 1500, height: 750, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'hopnhan_nho_720.mp4', audioFile: null, bytes: 69415, width: 1024, height: 512, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  // =========================================================================
  // v4.0.0 — SIX RENDERED GIFTS.
  //
  // Every gift in this catalogue is a pre-rendered 4 s MP4 produced offline with
  // Blender/Cycles (`tools/blender/render_gift_parametric.py`) and encoded to two
  // tiers (`tools/encode_gift_video.mjs`). Nothing is drawn on the phone.
  //
  // The previous 28 code-painted gifts are gone on purpose: a CustomPainter cannot
  // draw convincing volume light, and the result read as a cartoon next to a real
  // render. This is also how TikTok/抖音 gifts actually work — the app only plays a
  // file, which is why they can look expensive on a cheap phone.
  //
  // `low` tier falls back to `puppet` so a device that cannot decode the MP4 still
  // shows something instead of nothing.
  // =========================================================================
  {
    code: 'aurora',
    name: 'Cực quang',
    description: 'Rèm cực quang xanh lục tới tím, trôi chậm trong đêm.',
    diamonds: 199,
    emoji: '🌌',
    effect: 'video_aurora',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 97,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'aurora_1080.mp4', audioFile: null, bytes: 559267, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'aurora_720.mp4', audioFile: null, bytes: 210816, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'crystal',
    name: 'Tinh thạch',
    description: 'Tháp pha lê nhiều mặt, ánh băng lam toả từ bên trong.',
    diamonds: 299,
    emoji: '💎',
    effect: 'video_crystal',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 100,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'crystal_1080.mp4', audioFile: null, bytes: 442588, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'crystal_720.mp4', audioFile: null, bytes: 159059, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'ember',
    name: 'Hồng hoả',
    description: 'Cột than hồng bay lên, đỏ rực chuyển dần sang vàng.',
    diamonds: 399,
    emoji: '🔥',
    effect: 'video_ember',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 102,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'ember_1080.mp4', audioFile: null, bytes: 755803, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'ember_720.mp4', audioFile: null, bytes: 286551, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'halo',
    name: 'Thánh quang',
    description: 'Vòng hào quang trắng ngà, bụi sáng quay quanh.',
    diamonds: 599,
    emoji: '✨',
    effect: 'video_halo',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 105,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'halo_1080.mp4', audioFile: null, bytes: 452213, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'halo_720.mp4', audioFile: null, bytes: 167528, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'solar',
    name: 'Nhật hoàn',
    description: 'Vòng mặt trời cháy rực với vầng nhật hoa.',
    diamonds: 799,
    emoji: '☀️',
    effect: 'video_solar',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 108,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'solar_1080.mp4', audioFile: null, bytes: 559287, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'solar_720.mp4', audioFile: null, bytes: 199321, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'void',
    name: 'Hư không',
    description: 'Chân trời sự kiện với đĩa bồi tụ nghiêng, tím thẫm.',
    diamonds: 1499,
    emoji: '🕳️',
    effect: 'video_void',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 113,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'void_1080.mp4', audioFile: null, bytes: 357103, width: 1080, height: 1920, fps: 30 },
      { tier: 'mid', renderer: 'video', videoFile: 'void_720.mp4', audioFile: null, bytes: 130089, width: 720, height: 1280, fps: 30 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  // =========================================================================
  // v6.3 — MEDIUM & LUXURY YYEVA ALPHA-MP4 GIFTS (24 FPS + Strict 9:16 Safe Zone)
  //
  // Side-by-side Alpha-Separated H.264 MP4 (`[RGB left | Alpha mask right]`),
  // encoded with FFmpeg `setsar=1`, `hstack=inputs=2:shortest=1`, `yuv420p`,
  // `+faststart`, decoded via `shaders/vap_alpha.frag` on Impeller so the Live
  // Room stays 100% transparent behind every effect & strictly respects Safe Zone.
  // =========================================================================
  {
    code: 'canhdong_gio',
    name: 'Cánh Đồng Hoa Gió',
    description: 'Đồng cỏ lúa vàng đung đưa, dải gió sáng và hoa bồ công anh bay xóa nền trong Safe Zone.',
    diamonds: 269,
    emoji: '🌾',
    effect: 'video_canhdong_gio',
    soundUrl: null,
    rarity: 'epic',
    durationMs: 5500,
    sortOrder: 99,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'canhdong_gio_1080.mp4', audioFile: null, bytes: 1332628, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'canhdong_gio_720.mp4', audioFile: null, bytes: 591174, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'mua_saobang',
    name: 'Cơn Mưa Ký Ức',
    description: 'Mây trăng thả hạt mưa pha lê lấp lánh, chiếc ô phát sáng trong suốt và gợn nước lung linh.',
    diamonds: 349,
    emoji: '🌧️',
    effect: 'video_mua_saobang',
    soundUrl: null,
    rarity: 'epic',
    durationMs: 5500,
    sortOrder: 101,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'mua_saobang_1080.mp4', audioFile: null, bytes: 1095919, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'mua_saobang_720.mp4', audioFile: null, bytes: 566007, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'capdoi_tinhyeu',
    name: 'Đôi Uyên Ương Dưới Trăng',
    description: 'Cặp đôi tựa vai trên xích đu trăng khuyết vàng rực, dải lụa ánh sáng và trái tim bay xóa nền.',
    diamonds: 699,
    emoji: '💑',
    effect: 'video_capdoi_tinhyeu',
    soundUrl: null,
    rarity: 'epic',
    durationMs: 6000,
    sortOrder: 106,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'capdoi_tinhyeu_1080.mp4', audioFile: null, bytes: 359791, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'capdoi_tinhyeu_720.mp4', audioFile: null, bytes: 152723, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'phaohoa_ruc_ro',
    name: 'Đại Tiệc Pháo Hoa',
    description: 'Bảy loạt pháo hoa trái tim, hoa cúc vàng và liễu rủ ngọc lam bung sáng rực rỡ trên nền trong suốt.',
    diamonds: 899,
    emoji: '🎆',
    effect: 'video_phaohoa_ruc_ro',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 6500,
    sortOrder: 109,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'phaohoa_ruc_ro_1080.mp4', audioFile: null, bytes: 1343573, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'phaohoa_ruc_ro_720.mp4', audioFile: null, bytes: 654976, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'totinh_langman',
    name: 'Lời Tỏ Tình Ngọt Ngào',
    description: 'Thư tình mở bung thành nhẫn kim cương xoay trong cổng hoa hồng trái tim neon kèm dải tên YYEVA.',
    diamonds: 1099,
    emoji: '💍',
    effect: 'video_totinh_langman',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7000,
    sortOrder: 110,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'totinh_langman_1080.mp4', audioFile: null, bytes: 331764, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'totinh_langman_720.mp4', audioFile: null, bytes: 140036, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'vutru_nganha',
    name: 'Dải Ngân Hà Vũ Trụ',
    description: 'Hành tinh Sao Thổ pha lê vành đai 3D, xoáy ngân hà tím xanh và mưa sao băng xuyên không xóa nền.',
    diamonds: 1999,
    emoji: '🪐',
    effect: 'video_vutru_nganha',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7500,
    sortOrder: 115,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'vutru_nganha_1080.mp4', audioFile: null, bytes: 581242, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'vutru_nganha_720.mp4', audioFile: null, bytes: 245359, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  // =========================================================================
  // v6.2 / v6.3 — STORY & MEGA VIP YYEVA SUPER GIFTS
  // =========================================================================
  {
    code: 'hoiuc_muathu',
    name: 'Hồi Ức Mùa Thu',
    description: 'Băng phim vàng uốn lượn cùng khung ảnh Polaroid phát sáng, đèn flash ấm áp và lá phong mùa thu xoay rơi xóa nền.',
    diamonds: 449,
    emoji: '🍁',
    effect: 'video_hoiuc_muathu',
    soundUrl: null,
    rarity: 'epic',
    durationMs: 6000,
    sortOrder: 103,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'hoiuc_muathu_1080.mp4', audioFile: null, bytes: 1062851, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'hoiuc_muathu_720.mp4', audioFile: null, bytes: 475390, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'chuyendoita',
    name: 'Chuyện Đôi Ta',
    description: 'Thuyền giấy ánh sáng chở đôi tình nhân lướt trên cầu vồng sao giữa dòng đèn trời bay và dải tên YYEVA.',
    diamonds: 749,
    emoji: '⛵',
    effect: 'video_chuyendoita',
    soundUrl: null,
    rarity: 'epic',
    durationMs: 6000,
    sortOrder: 107,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'chuyendoita_1080.mp4', audioFile: null, bytes: 470233, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'chuyendoita_720.mp4', audioFile: null, bytes: 187788, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'thienduong_cotich',
    name: 'Thiên Đường Cổ Tích',
    description: 'Lâu đài pha lê cổ tích trên đảo mây trắng, cầu vồng phép thuật và đàn bướm tiên cánh phát sáng xóa nền.',
    diamonds: 1299,
    emoji: '🏰',
    effect: 'video_thienduong_cotich',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7500,
    sortOrder: 112,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'thienduong_cotich_1080.mp4', audioFile: null, bytes: 492019, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'thienduong_cotich_720.mp4', audioFile: null, bytes: 220088, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'sieuxe_neon',
    name: 'Siêu Xe Thể Thao Neon',
    description: 'Siêu xe Cyber Neon drift chéo trong Safe Zone với đèn pha laser, lửa nitro xanh tím và biển tên VIP YYEVA.',
    diamonds: 1799,
    emoji: '🏎️',
    effect: 'video_sieuxe_neon',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7000,
    sortOrder: 114,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'sieuxe_neon_1080.mp4', audioFile: null, bytes: 543128, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'sieuxe_neon_720.mp4', audioFile: null, bytes: 278667, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'duthuyen_hoanggia',
    name: 'Du Thuyền Hoàng Gia',
    description: 'Siêu du thuyền hoàng gia dát vàng rẽ sóng ngọc phát quang cùng pháo sáng sâm-panh và dải VIP YYEVA.',
    diamonds: 2399,
    emoji: '🛳️',
    effect: 'video_duthuyen_hoanggia',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7500,
    sortOrder: 116,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'duthuyen_hoanggia_1080.mp4', audioFile: null, bytes: 490129, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'duthuyen_hoanggia_720.mp4', audioFile: null, bytes: 198062, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'rong_anhsang',
    name: 'Rồng Ánh Sáng Vũ Trụ',
    description: 'Thần Long Ánh Sáng vàng-ngọc lam uốn lượn ôm viên ngọc rồng năng lượng phát sóng xung kích VIP toàn phòng.',
    diamonds: 2699,
    emoji: '🐉',
    effect: 'video_rong_anhsang',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 8000,
    sortOrder: 117,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'rong_anhsang_1080.mp4', audioFile: null, bytes: 1161241, width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'rong_anhsang_720.mp4', audioFile: null, bytes: 574010, width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'dnk_universe',
    name: 'DNK Universe',
    description: 'Siêu quà biểu tượng DNK Radio: Phi thuyền Sóng Âm trắng–vàng xuyên vòng sao Thổ equalizer cùng logo DNK và cá nhân hóa YYEVA 24fps.',
    diamonds: 2899,
    emoji: '🪐',
    effect: 'video_dnk_universe',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 8000,
    sortOrder: 118,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'dnk_universe_1080.mp4', audioFile: 'dnk_universe.m4a', bytes: statGiftAssetBytes('dnk_universe_1080.mp4', 1586729), width: 1500, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'dnk_universe_720.mp4', audioFile: 'dnk_universe.m4a', bytes: statGiftAssetBytes('dnk_universe_720.mp4', 735479), width: 1080, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  // =========================================================================
  // v5.0.1 — HẰNG NGA, the one gift that is deliberately NOT an MP4.
  //
  // It is the most expensive item in the shop and the only one whose subject is
  // a live figure, so a 4 s clip cannot do it justice: the point is that she
  // dances for fifteen seconds. The app renders her in real 3D
  // (`ChangE3dScene`), which needs no download, works on every tier including
  // `low`, and keeps the gift looking identical on all devices.
  //
  // `painted` is derived from the `painted_` effect prefix, and `durationMs` is
  // the authored scene length, so a client that only reads the catalog already
  // knows how long the moment lasts.
  // =========================================================================
  {
    code: 'hangnga',
    name: 'Hằng Nga',
    description: 'Vũ khúc Nguyệt cung: Hằng Nga múa dưới trăng, hoa sen nở, đèn trời bay.',
    diamonds: 2999,
    emoji: '🌙',
    effect: 'painted_hangnga',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 15000,
    sortOrder: 119,
  },
  // =========================================================================
  // v5.1.0 — THREE MORE PAINTED GIFTS.
  //
  // The client asked for Hằng Nga múa / Pháo hoa / Cánh đồng quê as PAG assets.
  // PAG is authored in After Effects with PAGExporter, and neither AE nor the
  // exporter exists in this repo or on the build machine; `pag_flutter` also has
  // no web target while this app ships web. So these ship as painted scenes —
  // the same renderer family as `hangnga` above — which needs no download, no
  // tier negotiation and works on every platform at once.
  //
  // They are NEW codes. No existing code changed meaning, so `gift_events`
  // history stays valid and a client that has not updated ignores them.
  //
  // All three are `legendary` on purpose: `giftPipeline/validation.ts` derives
  // `isFullscreen` from rarity, and the room-level fullscreen rate limit only
  // applies to it. A non-legendary entry here would render a 6–8 s full-screen
  // scene while bypassing the limiter that exists to stop a room being flooded
  // with them.
  // =========================================================================
  {
    code: 'hangngamua',
    name: 'Hằng Nga múa',
    description: 'Trăng lên sau rèm mây, Hằng Nga múa giữa Nguyệt cung, dải lụa bay theo tay áo.',
    diamonds: 1199,
    emoji: '🌕',
    effect: 'painted_hangngamua',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 8000,
    sortOrder: 111,
  },
  {
    code: 'phaohoa',
    name: 'Pháo hoa',
    description: 'Năm quả pháo hoa vàng đỏ nở liên tiếp trên bầu trời đêm, tàn lửa rơi chậm.',
    diamonds: 499,
    emoji: '🎆',
    effect: 'painted_phaohoa',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 6000,
    sortOrder: 104,
  },
  {
    code: 'canhdong',
    name: 'Cánh đồng quê',
    description: 'Hoàng hôn trên đồi cỏ, đôi tình nhân ngồi bên nhau đến khi trời đầy sao.',
    diamonds: 249,
    emoji: '🌾',
    effect: 'painted_canhdong',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 12000,
    sortOrder: 98,
  },
  // =========================================================================
  // v7.0.0 — THREE NEW ALPHA VECTOR GIFTS
  //
  // Drawn as pure Canvas2D (no bitmap sources) by
  // `tools/render_yyeva_gifts.mjs` and encoded through the same YYEVA
  // split-alpha pipeline as the rest of the catalogue, so the client plays them
  // with the GPU alpha shader and they composite over the live video with a
  // genuinely transparent background. Vector art keeps the files small
  // (80 KB – 1.4 MB) while still reading as layered, lit 3D.
  //
  // Visible size is half the file width (the file is `[RGB | Alpha]` side by
  // side); `width` / `height` below are the VISIBLE dimensions.
  //
  // Priced at the top of the ladder on purpose: they are new, hand-authored
  // scenes, and the catalogue's `sortOrder` → `diamonds` order is a strict
  // invariant pinned by `gift-assets.test.ts`. Hằng Nga keeps its crown.
  // =========================================================================
  {
    code: 'tang_hoa',
    name: 'Dâng Hoa Nguyệt Quế',
    description: 'Bó hoa hồng trắng và cẩm chướng hồng bung nở, nơ lụa vàng, cánh hoa xoáy bay.',
    diamonds: 3099,
    emoji: '💐',
    effect: 'video_tang_hoa',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4500,
    sortOrder: 121,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'tang_hoa_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('tang_hoa_1080.mp4', 180139), width: 512, height: 512, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'tang_hoa_720.mp4', audioFile: null, bytes: statGiftAssetBytes('tang_hoa_720.mp4', 81023), width: 384, height: 384, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'soi_trang',
    name: 'Soi Trăng Sáng',
    description: 'Đêm trăng tròn soi bóng xuống hồ, cô gái ngồi trên cầu đá ngắm trăng, sương và đom đóm bay.',
    diamonds: 3199,
    emoji: '🌕',
    effect: 'video_soi_trang',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 6000,
    sortOrder: 122,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'soi_trang_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('soi_trang_1080.mp4', 712053), width: 750, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'soi_trang_720.mp4', audioFile: null, bytes: statGiftAssetBytes('soi_trang_720.mp4', 260158), width: 540, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'co_trang_mua',
    name: 'Vũ Khúc Cổ Trang',
    description: 'Cô gái áo lụa đỏ-vàng múa quạt cổ trang, tay áo dài lượn sóng giữa đèn lồng son và bụi kim tuyến.',
    diamonds: 3399,
    emoji: '🏮',
    effect: 'video_co_trang_mua',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7500,
    sortOrder: 123,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'co_trang_mua_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('co_trang_mua_1080.mp4', 1434920), width: 750, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'co_trang_mua_720.mp4', audioFile: null, bytes: statGiftAssetBytes('co_trang_mua_720.mp4', 557934), width: 540, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'hoa_anh_dao',
    name: 'Hoa Anh Đào Bay',
    description: 'Cơn mưa cánh hoa anh đào hồng phấn xoay lật trong gió, từng cánh bắt sáng trên nền trời trong suốt.',
    diamonds: 3499,
    emoji: '🌸',
    effect: 'video_hoa_anh_dao',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 4500,
    sortOrder: 124,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'hoa_anh_dao_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('hoa_anh_dao_1080.mp4', 299008), width: 512, height: 512, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'hoa_anh_dao_720.mp4', audioFile: null, bytes: statGiftAssetBytes('hoa_anh_dao_720.mp4', 170496), width: 384, height: 384, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'cau_vong_sao',
    name: 'Cầu Vồng Sao',
    description: 'Bảy dải cầu vồng ánh sao rực rỡ với vệt sáng chạy dọc, lấp lánh như bụi thiên hà.',
    diamonds: 3599,
    emoji: '🌈',
    effect: 'video_cau_vong_sao',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7000,
    sortOrder: 125,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'cau_vong_sao_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('cau_vong_sao_1080.mp4', 480256), width: 750, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'cau_vong_sao_720.mp4', audioFile: null, bytes: statGiftAssetBytes('cau_vong_sao_720.mp4', 211968), width: 540, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'phao_dang',
    name: 'Pháo Đăng Trời',
    description: 'Cả bầu trời đèn trời giấy bay lên theo ba lớp chiều sâu, ánh lửa ấm lung linh giữa đêm.',
    diamonds: 3699,
    emoji: '🏮',
    effect: 'video_phao_dang',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 7500,
    sortOrder: 126,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'phao_dang_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('phao_dang_1080.mp4', 778240), width: 750, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'phao_dang_720.mp4', audioFile: null, bytes: statGiftAssetBytes('phao_dang_720.mp4', 385024), width: 540, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
  {
    code: 'den_long',
    name: 'Đèn Lồng Đêm Trăng',
    description: 'Trăng tròn vành vạnh giữa vòng đèn lồng son buông dây, xoay chậm như một nghi lễ Nguyệt cung.',
    diamonds: 3799,
    emoji: '🌕',
    effect: 'video_den_long',
    soundUrl: null,
    rarity: 'legendary',
    durationMs: 8000,
    sortOrder: 127,
    assetTiers: [
      { tier: 'high', renderer: 'video', videoFile: 'den_long_1080.mp4', audioFile: null, bytes: statGiftAssetBytes('den_long_1080.mp4', 706560), width: 750, height: 1334, fps: 24 },
      { tier: 'mid', renderer: 'video', videoFile: 'den_long_720.mp4', audioFile: null, bytes: statGiftAssetBytes('den_long_720.mp4', 389120), width: 540, height: 960, fps: 24 },
      { tier: 'low', renderer: 'puppet' },
    ],
  },
];

const ADMIN_SEEDS = [
  { username: 'thuyduy', displayName: 'Thùy Duy', email: 'thuyduy@dnkradio.app', passwordKey: 'thuyduy' as const },
  { username: 'chubosua', displayName: 'Chú Bò Sữa', email: 'chubosua@dnkradio.app', passwordKey: 'chubosua' as const },
];

async function seedAdmin(
  db: Db,
  seed: (typeof ADMIN_SEEDS)[number],
  password: string,
): Promise<{ created: boolean; passwordUpdated: boolean; id: string }> {
  const now = nowMs();
  const existing = await db.one<{ id: string; password_hash: string | null }>(
    'SELECT id, password_hash FROM users WHERE username = ?',
    [seed.username],
  );

  if (!existing) {
    const id = uuid();
    const passwordHash = await hashPassword(password);
    await db.run(
      `INSERT INTO users (id, username, email, display_name, bio, avatar_url, cover_url, role, provider,
        password_hash, diamonds, coins, is_unlimited_diamonds, ghost_mode, is_banned, ban_reason, ban_expires_at,
        level, xp, created_at, last_seen_at, updated_at)
       VALUES (?, ?, ?, ?, ?, NULL, NULL, 'superadmin', 'admin', ?, 999999, 0, 1, 1, 0, NULL, NULL, 99, 0, ?, ?, ?)`,
      [id, seed.username, seed.email, seed.displayName, 'Quản trị viên DNK Radio', passwordHash, now, now, now],
    );
    return { created: true, passwordUpdated: false, id };
  }

  // Keep privileges + ghost mode in sync; rotate the password when the env value changed.
  await db.run(
    `UPDATE users SET role = 'superadmin', provider = 'admin', is_unlimited_diamonds = 1, ghost_mode = 1,
       is_banned = 0, updated_at = ? WHERE id = ?`,
    [now, existing.id],
  );
  let passwordUpdated = false;
  const matches = await verifyPassword(password, existing.password_hash);
  if (!matches) {
    const passwordHash = await hashPassword(password);
    await db.run('UPDATE users SET password_hash = ? WHERE id = ?', [passwordHash, existing.id]);
    passwordUpdated = true;
  }
  return { created: false, passwordUpdated, id: existing.id };
}

async function seedGifts(db: Db): Promise<number> {
  const now = nowMs();
  for (const gift of GIFT_SEED) {
    await db.run(
      `INSERT INTO gifts (code, name, description, diamonds, emoji, effect, sound_url, rarity, enabled, duration_ms, sort_order, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)
       ON CONFLICT (code) DO UPDATE SET
         name = excluded.name,
         description = excluded.description,
         diamonds = excluded.diamonds,
         emoji = excluded.emoji,
         effect = excluded.effect,
         sound_url = excluded.sound_url,
         rarity = excluded.rarity,
         enabled = 1,
         duration_ms = excluded.duration_ms,
         sort_order = excluded.sort_order`,
      [
        gift.code,
        gift.name,
        gift.description,
        gift.diamonds,
        gift.emoji,
        gift.effect,
        gift.soundUrl,
        gift.rarity,
        gift.durationMs,
        gift.sortOrder,
        now,
      ],
    );
  }
  // Retire gifts the seed no longer declares.
  //
  // INSERT-only seeding left the 28 retired painted gifts live forever in any
  // database that had been seeded before the catalogue was cut to six — the
  // production catalog served 34 gifts while every test passed on a fresh DB.
  //
  // Disabled, not deleted: `gift_events.gift_code` references these rows and
  // deleting one would orphan a user's purchase history. The catalog query filters
  // `enabled = 1`, so a retired gift vanishes from the shop and its history stays
  // readable.
  const wanted = GIFT_SEED.map((gift) => gift.code);
  if (wanted.length > 0) {
    const placeholders = wanted.map(() => '?').join(', ');
    await db.run(`UPDATE gifts SET enabled = 0 WHERE code NOT IN (${placeholders})`, wanted);
  }

  return GIFT_SEED.length;
}

/**
 * Build the absolute asset URL from config (never hardcode a domain).
 * `PUBLIC_BASE_URL` is already origin-only (no trailing slash — config normalises it).
 */
function giftAssetUrl(publicBaseUrl: string, file: string): string {
  const base = publicBaseUrl.replace(/\/+$/, '');
  return `${base}${GIFT_ASSETS_URL_PREFIX}/${file.replace(/^\/+/, '')}`;
}

/**
 * Seed the per-tier render assets. Idempotent: `ON CONFLICT (gift_code, tier) DO
 * UPDATE` re-asserts the seed values so a fresh boot is deterministic. Rows the
 * current seed no longer declares are deleted, so downgrading a gift to puppet
 * can never leave a dangling video URL behind.
 */
async function seedGiftAssetTiers(db: Db, publicBaseUrl: string): Promise<number> {
  const now = nowMs();
  let written = 0;
  const expected = new Set<string>();
  for (const gift of GIFT_SEED) {
    for (const tier of gift.assetTiers ?? []) {
      expected.add(`${gift.code}\u0000${tier.tier}`);
      const videoUrl =
        tier.renderer === 'video' && tier.videoFile ? giftAssetUrl(publicBaseUrl, tier.videoFile) : null;
      const audioUrl =
        tier.renderer === 'video' && tier.audioFile ? giftAssetUrl(publicBaseUrl, tier.audioFile) : null;
      await db.run(
        `INSERT INTO gift_asset_tiers (gift_code, tier, renderer, video_url, audio_url, bytes, width, height, fps, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (gift_code, tier) DO UPDATE SET
           renderer = excluded.renderer,
           video_url = excluded.video_url,
           audio_url = excluded.audio_url,
           bytes = excluded.bytes,
           width = excluded.width,
           height = excluded.height,
           fps = excluded.fps,
           updated_at = excluded.updated_at`,
        [
          gift.code,
          tier.tier,
          tier.renderer,
          videoUrl,
          audioUrl,
          tier.bytes ?? null,
          tier.width ?? null,
          tier.height ?? null,
          tier.fps ?? null,
          now,
        ],
      );
      written += 1;
    }
  }
  // Remove rows for (gift, tier) pairs the current seed no longer declares.
  const existing = await db.all<{ gift_code: string; tier: string }>('SELECT gift_code, tier FROM gift_asset_tiers');
  for (const row of existing) {
    if (expected.has(`${row.gift_code}\u0000${row.tier}`)) continue;
    await db.run('DELETE FROM gift_asset_tiers WHERE gift_code = ? AND tier = ?', [row.gift_code, row.tier]);
  }
  return written;
}

export async function runSeed(db: Db, config: Config): Promise<SeedSummary> {
  const summary: SeedSummary = {
    admins: [],
    adminPasswordsUpdated: [],
    gifts: 0,
    giftAssetTiers: 0,
  };

  for (const seed of ADMIN_SEEDS) {
    const password = seed.passwordKey === 'thuyduy' ? config.adminPasswordThuyDuy : config.adminPasswordChuBoSua;
    const result = await seedAdmin(db, seed, password);
    // v6.0: Also seed isolated staff_admins table for Zero-Trust Admin Portal + TOTP MFA
    const staffId = `staff_admin_${seed.username}`;
    const cfEmail = `${seed.username}@admin.dnkradio.internal`;
    const pwHash = await hashPassword(password);
    const now = nowMs();
    await db.run(
      `INSERT INTO staff_admins (
        id, username, display_name, cf_access_email, password_hash, totp_secret, totp_enabled, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, 1, 1, ?, ?)
      ON CONFLICT (username) DO UPDATE SET
        password_hash = excluded.password_hash,
        totp_secret = excluded.totp_secret,
        updated_at = excluded.updated_at`,
      [staffId, seed.username, seed.displayName, cfEmail, pwHash, config.adminPortalTotpSecret, now, now],
    );
    summary.admins.push(seed.username);
    if (result.passwordUpdated) summary.adminPasswordsUpdated.push(seed.username);
  }
  summary.gifts = await seedGifts(db);
  summary.giftAssetTiers = await seedGiftAssetTiers(db, config.publicBaseUrl);

  logger.info('seed_completed', { ...summary, demoContent: 0 });
  return summary;
}
