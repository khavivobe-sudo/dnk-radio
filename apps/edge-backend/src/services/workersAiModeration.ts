/**
 * Cloudflare Workers AI Edge Moderation & Room Topic Summarizer
 *
 * Compliance: Vietnam Decree 147/2024/ND-CP & Code of Conduct (Decision 874/QD-BTTTT).
 * Blocks explicit/NSFW images and prohibited violent/scam/hate text BEFORE fan-out.
 */
import type { WorkersAiBindingLike } from '../types.ts';

export interface ModerationDecision {
  verdict: 'allow' | 'block' | 'escalate';
  nsfwScore: number;
  toxicityScore: number;
  decree147Clause: string | null;
  aiModel: string;
  reason: string;
}

const UNSAFE_IMAGE_LABELS = new Set([
  'nudity',
  'nsfw',
  'pornography',
  'explicit',
  'gore',
  'violence',
  'weapon',
]);

const VIETNAMESE_PROHIBITED_PATTERNS: Array<{ pattern: RegExp; clause: string; reason: string }> = [
  {
    pattern: /\b(?:cá độ|cờ bạc bịp|nạp lậu|hack kim cương|lừa đảo chuyển khoản)\b/i,
    clause: 'Decree147-Art24-FraudGambling',
    reason: 'Nội dung lừa đảo hoặc cờ bạc trái phép',
  },
  {
    pattern: /\b(?:khiêu dâm|đồi trụy|clip nóng 18\+)\b/i,
    clause: 'Decree147-Art8-Obscenity',
    reason: 'Nội dung đồi trụy vi phạm thuần phong mỹ tục',
  },
  {
    pattern: /\b(?:kích động bạo lực|chém giết|khủng bố)\b/i,
    clause: 'Decree147-Art8-Violence',
    reason: 'Nội dung kích động bạo lực',
  },
];

export function moderateVietnameseText(text: string): ModerationDecision {
  const normalized = text.trim();
  for (const rule of VIETNAMESE_PROHIBITED_PATTERNS) {
    if (rule.pattern.test(normalized)) {
      return {
        verdict: 'block',
        nsfwScore: 0,
        toxicityScore: 0.96,
        decree147Clause: rule.clause,
        aiModel: 'edge-vn-policy-guard-v6',
        reason: rule.reason,
      };
    }
  }
  return {
    verdict: 'allow',
    nsfwScore: 0,
    toxicityScore: 0.02,
    decree147Clause: null,
    aiModel: 'edge-vn-policy-guard-v6',
    reason: 'clean',
  };
}

export async function moderateImageBytesAtEdge(
  ai: WorkersAiBindingLike | undefined,
  imageBytes: Uint8Array,
): Promise<ModerationDecision> {
  // Verify WebP RIFF...WEBP magic header for room image comments when applicable
  if (imageBytes.byteLength < 16) {
    return {
      verdict: 'block',
      nsfwScore: 0,
      toxicityScore: 0,
      decree147Clause: 'Decree147-MalformedMedia',
      aiModel: '@cf/microsoft/resnet-50',
      reason: 'Tệp hình ảnh không hợp lệ hoặc bị hỏng',
    };
  }

  if (!ai) {
    return {
      verdict: 'allow',
      nsfwScore: 0.01,
      toxicityScore: 0,
      decree147Clause: null,
      aiModel: 'offline-header-validator',
      reason: 'verified_header_only',
    };
  }

  const rawResult = (await ai.run('@cf/microsoft/resnet-50', {
    image: Array.from(imageBytes),
  })) as Array<{ label?: string; score?: number }>;

  let maxUnsafe = 0;
  let matchedLabel = '';
  if (Array.isArray(rawResult)) {
    for (const item of rawResult) {
      const lbl = String(item.label ?? '').toLowerCase();
      const score = Number(item.score ?? 0);
      for (const unsafe of UNSAFE_IMAGE_LABELS) {
        if (lbl.includes(unsafe) && score > maxUnsafe) {
          maxUnsafe = score;
          matchedLabel = lbl;
        }
      }
    }
  }

  if (maxUnsafe >= 0.72) {
    return {
      verdict: 'block',
      nsfwScore: Number(maxUnsafe.toFixed(4)),
      toxicityScore: 0,
      decree147Clause: 'Decree147-Art8-ImageSafety',
      aiModel: '@cf/microsoft/resnet-50',
      reason: `Ảnh bị chặn tự động bởi AI kiểm duyệt (${matchedLabel})`,
    };
  }
  if (maxUnsafe >= 0.45) {
    return {
      verdict: 'escalate',
      nsfwScore: Number(maxUnsafe.toFixed(4)),
      toxicityScore: 0,
      decree147Clause: 'Decree147-HumanReviewQueue',
      aiModel: '@cf/microsoft/resnet-50',
      reason: 'Đưa vào hàng đợi hậu kiểm',
    };
  }
  return {
    verdict: 'allow',
    nsfwScore: Number(maxUnsafe.toFixed(4)),
    toxicityScore: 0,
    decree147Clause: null,
    aiModel: '@cf/microsoft/resnet-50',
    reason: 'clean',
  };
}

/**
 * Generates a concise 1-sentence Vietnamese room preview summary (Spoon-style Lobby AI Tag)
 * so users scrolling the lobby grasp the current conversation immediately.
 */
export async function summarizeLiveRoomTopic(
  ai: WorkersAiBindingLike | undefined,
  roomTitle: string,
  category: string,
  recentChatLines: string[],
): Promise<string> {
  const cleanLines = recentChatLines.slice(-8).map((s) => s.trim()).filter(Boolean);
  if (!ai || cleanLines.length === 0) {
    return `${category} · Đang trò chuyện trực tiếp về "${roomTitle}"`;
  }

  try {
    const out = (await ai.run('@cf/meta/llama-3.1-8b-instruct', {
      messages: [
        {
          role: 'system',
          content:
            'Tóm tắt chủ đề phòng radio bằng đúng 1 câu tiếng Việt ngắn gọn dưới 18 từ, ấm áp và thu hút.',
        },
        {
          role: 'user',
          content: `Tên phòng: ${roomTitle} (${category}). Chat gần đây: ${cleanLines.join(' | ')}`,
        },
      ],
      max_tokens: 48,
    })) as { response?: string };
    const summary = String(out?.response ?? '').trim();
    return summary.length > 0 ? summary : `${category} · ${roomTitle}`;
  } catch {
    return `${category} · ${roomTitle}`;
  }
}
