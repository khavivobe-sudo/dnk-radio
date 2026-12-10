/**
 * Built-in sticker catalog (v3.5.0 R1 — Telegram-grade chat).
 *
 * Stickers are **app-side art**, not uploads: the server only owns the id list
 * so sending/receiving a sticker is a tiny `{ type: 'sticker', stickerId }`
 * message instead of a multi-megabyte image upload. The client maps the id to a
 * bundled painted widget; an unknown id still renders as a friendly placeholder,
 * so adding art later never requires a server migration.
 *
 * The catalog is static (no DB table) on purpose:
 *  - it is product config, exactly like the gift catalog's static codes;
 *  - stickers must never be "seeded" into a production database, or a bad seed
 *    would leave dangling ids in chat history forever;
 *  - the server can still validate every send in O(1) against the Set below.
 */

export interface StickerDto {
  /** Stable id persisted inside `dm_messages.sticker_id`. */
  id: string;
  /** Human label (Vietnamese) used by tooltips / a11y. */
  name: string;
  /** Emoji shown by clients that cannot render the painted art. */
  emoji: string;
  /** Catalog group so the picker can show tabs. */
  pack: string;
  /** Longest side of the painted art, in logical pixels. */
  size: number;
}

export const STICKER_PACKS = ['nhan_vat', 'cam_xuc', 'dang_yeu', 'phong_cach'] as const;

export const STICKERS: readonly StickerDto[] = [
  // pack: biểu cảm nhân vật (chibi mascots custom-painted on client)
  { id: 'nv_meo_vui', name: 'Mèo Vui Vẻ', emoji: '😸', pack: 'nhan_vat', size: 160 },
  { id: 'nv_meo_yeu', name: 'Mèo Tim Bay', emoji: '😻', pack: 'nhan_vat', size: 160 },
  { id: 'nv_tho_khoc', name: 'Thỏ Mếu Máu', emoji: '😿', pack: 'nhan_vat', size: 160 },
  { id: 'nv_gau_gian', name: 'Gấu Phồng Má', emoji: '😤', pack: 'nhan_vat', size: 160 },
  { id: 'nv_cao_ngai', name: 'Cáo Đỏ Mặt', emoji: '😳', pack: 'nhan_vat', size: 160 },
  { id: 'nv_cun_chao', name: 'Cún Chào Bạn', emoji: '🐶', pack: 'nhan_vat', size: 160 },
  { id: 'nv_meo_ngu', name: 'Mèo Buồn Ngủ', emoji: '😴', pack: 'nhan_vat', size: 160 },
  { id: 'nv_tho_hon', name: 'Thỏ Gửi Hôn', emoji: '😘', pack: 'nhan_vat', size: 160 },
  { id: 'nv_gau_co_len', name: 'Gấu Cố Lên', emoji: '💪', pack: 'nhan_vat', size: 160 },
  { id: 'nv_cao_bat_ngo', name: 'Cáo Hết Hồn', emoji: '😮', pack: 'nhan_vat', size: 160 },
  { id: 'nv_meo_dj', name: 'Mèo DJ Quẩy', emoji: '🎧', pack: 'nhan_vat', size: 160 },
  { id: 'nv_cun_cuoi', name: 'Cún Cười Xỉu', emoji: '🤣', pack: 'nhan_vat', size: 160 },
  // pack: cảm xúc
  { id: 'vui_ve', name: 'Vui vẻ', emoji: '😄', pack: 'cam_xuc', size: 160 },
  { id: 'cuoi_ngat', name: 'Cười ngất', emoji: '🤣', pack: 'cam_xuc', size: 160 },
  { id: 'khoc_vo', name: 'Khóc vỡ', emoji: '😭', pack: 'cam_xuc', size: 160 },
  { id: 'tuc_gian', name: 'Tức giận', emoji: '😤', pack: 'cam_xuc', size: 160 },
  { id: 'ngai_ngung', name: 'Ngại ngùng', emoji: '😳', pack: 'cam_xuc', size: 160 },
  { id: 'ngac_nhien', name: 'Ngạc nhiên', emoji: '😮', pack: 'cam_xuc', size: 160 },
  // pack: đáng yêu
  { id: 'yeu_thuong', name: 'Yêu thương', emoji: '🥰', pack: 'dang_yeu', size: 160 },
  { id: 'om_ap', name: 'Ôm ấp', emoji: '🤗', pack: 'dang_yeu', size: 160 },
  { id: 'hon_gio', name: 'Hôn gió', emoji: '😘', pack: 'dang_yeu', size: 160 },
  { id: 'tim_rong', name: 'Tim rộng', emoji: '💖', pack: 'dang_yeu', size: 160 },
  { id: 'meo_con', name: 'Mèo con', emoji: '🐱', pack: 'dang_yeu', size: 160 },
  { id: 'gau_bong', name: 'Gấu bông', emoji: '🧸', pack: 'dang_yeu', size: 160 },
  // pack: phong cách
  { id: 'dang_yeu_doi', name: 'Dáng yêu đời', emoji: '😎', pack: 'phong_cach', size: 160 },
  { id: 'chao_ban', name: 'Chào bạn', emoji: '👋', pack: 'phong_cach', size: 160 },
  { id: 'co_vu', name: 'Cố vũ', emoji: '💪', pack: 'phong_cach', size: 160 },
  { id: 'cung_chuc', name: 'Cụng chúc', emoji: '🥂', pack: 'phong_cach', size: 160 },
  { id: 'ngoi_sao', name: 'Ngôi sao', emoji: '⭐', pack: 'phong_cach', size: 160 },
  { id: 'banh_trang', name: 'Bánh tráng', emoji: '🌙', pack: 'phong_cach', size: 160 },
];

const BY_ID = new Map(STICKERS.map((sticker) => [sticker.id, sticker]));

/** O(1) validation used by the send path. */
export function findSticker(id: string | null | undefined): StickerDto | null {
  if (!id) return null;
  return BY_ID.get(id) ?? null;
}

export function isKnownSticker(id: string | null | undefined): boolean {
  return findSticker(id) !== null;
}

/** `GET /stickers` — catalog grouped by pack, so the picker needs one request. */
export function stickerCatalog(): { packs: Array<{ pack: string; items: StickerDto[] }>; total: number } {
  const packs = STICKER_PACKS.map((pack) => ({
    pack,
    items: STICKERS.filter((sticker) => sticker.pack === pack),
  })).filter((entry) => entry.items.length > 0);
  return { packs, total: STICKERS.length };
}
