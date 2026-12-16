/** Media upload route (contract §2.7 #80). Accepts multipart `file` OR JSON base64. */
import { Router } from 'express';
import express from 'express';
import { z } from 'zod';
import { ApiError, badRequest } from '../lib/errors.ts';
import { clientIp, currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { recordSecurityStrike } from '../services/intrusionGuard.ts';
import {
  decodeBase64,
  saveAndModerateUpload,
  UPLOAD_PURPOSES,
  validatePurpose,
  type TestModerationOverrides,
} from '../services/media.ts';
import { readMultipartFile } from '../middleware/upload.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, type RouteDeps } from './helpers.ts';

const purposeEnum = z.enum([...UPLOAD_PURPOSES] as [string, ...string[]]);

const mediaJsonSchema = z.object({
  dataBase64: z.string().min(4),
  mimeType: z.string().max(100).nullish(),
  filename: z.string().max(255).nullish(),
  purpose: purposeEnum.nullish(),
});

function readTestModerationOverrides(req: express.Request): TestModerationOverrides | undefined {
  const verdict = req.headers['x-test-moderation-verdict'];
  const scoreRaw = req.headers['x-test-moderation-nsfw-score'];
  if (verdict === undefined && scoreRaw === undefined) return undefined;
  const nsfwScore = typeof scoreRaw === 'string' && scoreRaw.trim() !== '' ? Number(scoreRaw) : null;
  return {
    verdict: typeof verdict === 'string' ? verdict.trim().toLowerCase() : null,
    nsfwScore: nsfwScore !== null && Number.isFinite(nsfwScore) ? nsfwScore : null,
  };
}

export function createMediaRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const uploadLimit = createScopedRateLimit(deps.config, { rpm: 30, scope: 'media_upload' });
  // v3.5.0 — the multipart ceiling must cover the LARGEST allowed upload, not
  // just the image one, or a 15 MB room-music file is rejected by the body
  // parser before `saveUpload` ever sees it. `saveUpload` still enforces the
  // per-purpose limit afterwards, so nothing larger than allowed is stored.
  const multipartLimitMb = Math.max(
    2,
    deps.config.maxUploadMb + 2,
    deps.config.maxCoverUploadMb + 2,
    deps.config.maxMusicUploadMb + 2,
  );
  const rawMultipart = express.raw({ type: ['multipart/form-data'], limit: `${multipartLimitMb}mb` });

  router.post(
    '/media',
    auth,
    uploadLimit,
    rawMultipart,
    h(async (req, res) => {
      const user = currentUser(req);
      const contentType = String(req.headers['content-type'] ?? '');
      const testOverrides = deps.config.env === 'test' && !deps.config.isProd ? readTestModerationOverrides(req) : undefined;
      try {
        if (contentType.toLowerCase().startsWith('multipart/form-data')) {
          const part = readMultipartFile(req);
          if (!part) throw badRequest('Thiếu trường tệp "file" trong multipart');
          const rawPurpose = (req.query?.purpose ?? '') as unknown;
          const purpose = rawPurpose === '' ? null : validatePurpose(rawPurpose);
          const saved = await saveAndModerateUpload(deps.db, deps.config, {
            buffer: part.buffer,
            mimeType: part.mimeType,
            filename: part.filename,
            purpose,
            authorId: user.id,
            testOverrides,
          });
          res.json(saved);
          return;
        }
        const body = parse(mediaJsonSchema, bodyOf(req));
        const purpose = body.purpose ?? null;
        const { buffer, mime } = decodeBase64(body.dataBase64, body.mimeType);
        const saved = await saveAndModerateUpload(deps.db, deps.config, {
          buffer,
          mimeType: mime,
          filename: body.filename ?? null,
          purpose,
          authorId: user.id,
          testOverrides,
        });
        res.json(saved);
      } catch (err) {
        if (err instanceof ApiError && err.status === 415) {
          recordSecurityStrike(clientIp(req), 'webshell_upload', req.path, {
            threshold: deps.config.intrusionQuarantineThreshold,
          });
        }
        throw err;
      }
    }),
  );

  return router;
}
