/** Media upload route (contract §2.7 #80). Accepts multipart `file` OR JSON base64. */
import { Router } from 'express';
import express from 'express';
import { z } from 'zod';
import { badRequest } from '../lib/errors.ts';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { decodeBase64, saveUpload, UPLOAD_PURPOSES, validatePurpose } from '../services/media.ts';
import { readMultipartFile } from '../middleware/upload.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, type RouteDeps } from './helpers.ts';

const purposeEnum = z.enum([...UPLOAD_PURPOSES] as [string, ...string[]]);

const mediaJsonSchema = z.object({
  dataBase64: z.string().min(4),
  mimeType: z.string().max(100).optional(),
  purpose: purposeEnum.optional(),
});

export function createMediaRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  // v3.5.0 — the multipart ceiling must cover the LARGEST allowed upload, not
  // just the image one, or a 15 MB room-music file is rejected by the body
  // parser before `saveUpload` ever sees it. `saveUpload` still enforces the
  // per-purpose limit afterwards, so nothing larger than allowed is stored.
  const multipartLimitMb = Math.max(2, deps.config.maxUploadMb + 2, deps.config.maxMusicUploadMb + 2);
  const rawMultipart = express.raw({ type: ['multipart/form-data'], limit: `${multipartLimitMb}mb` });

  router.post(
    '/media',
    auth,
    rawMultipart,
    h(async (req, res) => {
      currentUser(req);
      const contentType = String(req.headers['content-type'] ?? '');
      // v3.5.0 — the purpose decides the size ceiling (`purpose:'music'` may be
      // up to `maxMusicUploadMb`, everything else stays at `maxUploadMb`), so it
      // has to reach `saveUpload` on BOTH transport paths.
      if (contentType.startsWith('multipart/form-data')) {
        const part = readMultipartFile(req);
        if (!part) throw badRequest('Thiếu trường tệp "file" trong multipart');
        const rawPurpose = (req.query?.purpose ?? '') as unknown;
        const purpose = rawPurpose === '' ? null : validatePurpose(rawPurpose);
        const saved = saveUpload(deps.config, { buffer: part.buffer, mimeType: part.mimeType, purpose });
        res.json(saved);
        return;
      }
      const body = parse(mediaJsonSchema, bodyOf(req));
      const purpose = body.purpose ?? null;
      const { buffer, mime } = decodeBase64(body.dataBase64, body.mimeType);
      const saved = saveUpload(deps.config, { buffer, mimeType: mime, purpose });
      res.json(saved);
    }),
  );

  return router;
}
