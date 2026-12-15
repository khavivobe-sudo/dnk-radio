/** Legal disclaimer + public app config (gift catalog / features / min version). */
import type { Db } from '../db/types.ts';
import { config } from '../config.ts';
import { giftCatalog } from './gifts.ts';
import { isLiveKitConfigured } from './livekit.ts';

export const DISCLAIMER_UPDATED_AT = '2026-01-01T00:00:00.000Z';

export interface DisclaimerSection {
  heading: string;
  body: string;
}

export interface Disclaimer {
  title: string;
  sections: DisclaimerSection[];
  updatedAt: string;
}

/**
 * IMPORTANT: this is verbatim client-supplied Vietnamese legal copy.
 * Do not paraphrase or reformat — the Flutter app must display it exactly.
 */
const DISCLAIMER: Disclaimer = {
  title: 'TUYÊN BỐ MIỄN TRỪ TRÁCH NHIỆM CỦA DNK RADIO',
  updatedAt: DISCLAIMER_UPDATED_AT,
  sections: [
    {
      heading: 'Trách nhiệm Nội dung Người dùng (UGC)',
      body: 'DNK Radio là nền tảng công nghệ cung cấp không gian truyền thanh trực tuyến và giao lưu cộng đồng theo thời gian thực. Mọi phát ngôn, âm thanh, hình ảnh, bài viết và hành vi tương tác trong phòng Live hoặc trên trang cá nhân đều thuộc trách nhiệm cá nhân hoàn toàn của người phát sóng (DJ) và người dùng. DNK Radio không đại diện hay chịu trách nhiệm pháp lý cho các quan điểm cá nhân phát sinh từ người dùng.',
    },
    {
      heading: 'Quy tắc Cộng đồng & Kiểm duyệt',
      body: 'Nghiêm cấm tuyệt đối việc phát tán nội dung vi phạm pháp luật, kích động bạo lực, đồi trụy, lừa đảo, xúc phạm danh dự cá nhân/tổ chức hoặc vi phạm bản quyền. Ban quản trị DNK Radio có toàn quyền giám sát, ngắt sóng trực tiếp ngay lập tức và khóa vĩnh viễn tài khoản vi phạm mà không cần báo trước.',
    },
    {
      heading: 'Vật phẩm Ảo & Kim Cương',
      body: 'Điểm thưởng và Kim Cương trong ứng dụng là đơn vị vật phẩm ảo phục vụ mục đích giải trí và tặng quà tương tác trong hệ sinh thái DNK Radio, không có giá trị quy đổi ngược thành tiền mặt hay tài sản ngoài đời thực dưới bất kỳ hình thức nào.',
    },
    {
      heading: 'Gián đoạn Kỹ thuật',
      body: 'Chúng tôi luôn nỗ lực duy trì chất lượng truyền dẫn thời gian thực ổn định nhất, nhưng không chịu trách nhiệm đối với các thiệt hại gián tiếp phát sinh từ sự cố đường truyền Internet của người dùng, sự cố hạ tầng viễn thông hoặc các trường hợp bất khả kháng.',
    },
  ],
};

export function getDisclaimer(): Disclaimer {
  return DISCLAIMER;
}

export function legalDisclaimerText(): string {
  return DISCLAIMER.sections.map((section) => `${section.heading}\n${section.body}`).join('\n\n');
}

/**
 * Rollout switches served to the client as `featureFlags`.
 *
 * Kept separate from `features`, which describes what this server *can* do. A
 * flag is a behaviour switch: `gift_video_tiers=0` makes the app fall back to
 * the painted gift path without shipping a build.
 *
 * Values come from `FLAG_<UPPER_SNAKE>` in the environment, so flipping one is a
 * restart rather than a release. The defaults here mirror `FeatureFlag.fallback`
 * in the Flutter app — if they drift, the same flag reads differently before and
 * after the first `/config` fetch, which only shows up on a cold start over a
 * slow network.
 */
export function getFeatureFlags(): Record<string, boolean> {
  const read = (key: string, fallback: boolean): boolean => {
    const raw = process.env[`FLAG_${key.toUpperCase()}`];
    if (raw === undefined || raw.trim() === '') return fallback;
    const normalised = raw.trim().toLowerCase();
    if (normalised === '1' || normalised === 'true' || normalised === 'yes' || normalised === 'on') return true;
    if (normalised === '0' || normalised === 'false' || normalised === 'no' || normalised === 'off') return false;
    return fallback;
  };
  return {
    live_atmosphere: read('live_atmosphere', true),
    live_reactions: read('live_reactions', true),
    live_room_themes: read('live_room_themes', true),
    gift_video_tiers: read('gift_video_tiers', true),
    gift_post_process: read('gift_post_process', true),
    social_stories: read('social_stories', true),
    social_polls: read('social_polls', true),
    // Communities default ON.
    //
    // This used to default to `false` with the note "the endpoints may not be
    // deployed yet, and a 404 in a primary tab is worse than a hidden feature".
    // That reasoning has expired: the community endpoints have shipped and the
    // Community tab is now one of the five primary destinations, so defaulting
    // off hid a working feature from every deployment that did not remember to
    // set the env var. An operator who really wants it hidden can still set
    // `FEATURE_SOCIAL_COMMUNITIES=0`.
    social_communities: read('social_communities', true),
    rich_motion: read('rich_motion', true),
    developer_options: read('developer_options', false),
  };
}

export async function getAppConfig(db: Db) {
  const { items } = await giftCatalog(db);
  return {
    minAppVersion: config.minAppVersion,
    gifts: items,
    legalDisclaimer: legalDisclaimerText(),
    // Capabilities — what this server can do, not how the client should behave.
    features: {
      webrtcMesh: true,
      livekit: isLiveKitConfigured(),
      decree147: config.decree147Enforce,
      requireEmailVerify: config.requireEmailVerify,
    },
    // Rollout switches. Additive: an older client ignores the field entirely.
    featureFlags: getFeatureFlags(),
    // Public OAuth client id so an installed APK can enable Google sign-in
    // without a rebuild. Empty when the deployment has not set one.
    googleClientId: config.googleServerClientId,
  };
}
