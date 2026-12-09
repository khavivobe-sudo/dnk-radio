/**
 * Origin Anti-Hotlink, CORP & Signed-Media Guard (`/uploads/*` & `/gift-assets/*`)
 *
 * Defense-in-depth mirror of Cloudflare Edge Shield's hotlink blocker:
 *  - Sets `Cross-Origin-Resource-Policy: same-site`
 *  - Blocks cross-site `Sec-Fetch-Site: cross-site` or untrusted `Referer`/`Origin` (`403 HOTLINK_BLOCKED`)
 *  - Allows trusted DNK domains and native mobile apps (no browser Referer/Origin/Sec-Fetch-Site)
 *  - Validates HMAC-SHA256 expiring media signatures when `?exp=&sig=` are presented
 */
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { clientIp } from '../lib/http.ts';
import { verifyMediaSignature } from '../lib/mediaSignature.ts';
import { recordSecurityStrike } from '../services/intrusionGuard.ts';

const BUILTIN_TRUSTED_HOSTS = new Set([
  'app.dunukha.store',
  'api.dunukha.store',
  'dunukha.store',
  'www.dunukha.store',
  'admin.dunukha.store',
]);

const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]']);

function parseHost(raw: string | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed === 'null') return null;
  try {
    return new URL(trimmed).hostname.toLowerCase();
  } catch {
    return '__invalid__';
  }
}

function isAllowedOriginOrReferer(
  raw: string | undefined,
  trustedHosts: Set<string>,
  reqHost: string,
  isProd: boolean,
): 'absent' | 'allowed' | 'blocked' {
  if (!raw) return 'absent';
  const trimmed = raw.trim();
  if (!trimmed) return 'absent';
  if (trimmed.toLowerCase() === 'null') return 'blocked';
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return 'blocked';
  }
  if (parsed.username !== '' || parsed.password !== '') return 'blocked';
  const host = parsed.hostname.toLowerCase();
  const isLocal = !isProd && LOCAL_HOSTS.has(host);

  if (parsed.protocol === 'https:') {
    if (isProd && parsed.port !== '') return 'blocked';
    if (trustedHosts.has(host) || (reqHost && host === reqHost) || isLocal) {
      return 'allowed';
    }
    return 'blocked';
  }

  if (parsed.protocol === 'http:' && !isProd) {
    if (trustedHosts.has(host) || (reqHost && host === reqHost) || LOCAL_HOSTS.has(host)) {
      return 'allowed';
    }
  }

  return 'blocked';
}

function buildTrustedHostSet(config: Config): Set<string> {
  const hosts = new Set(BUILTIN_TRUSTED_HOSTS);
  for (const raw of [config.publicBaseUrl, ...config.corsOrigin.split(',')]) {
    const host = parseHost(raw);
    if (host && host !== '__invalid__') hosts.add(host);
  }
  if (!config.isProd) {
    for (const local of LOCAL_HOSTS) hosts.add(local);
  }
  return hosts;
}

export function createAntiHotlinkGuard(config: Config) {
  const trustedHosts = buildTrustedHostSet(config);

  return (req: Request, res: Response, next: NextFunction): void => {
    res.setHeader('Cross-Origin-Resource-Policy', 'same-site');

    const reqHost = String(req.hostname || '').toLowerCase();
    const refererState = isAllowedOriginOrReferer(
      typeof req.headers.referer === 'string' ? req.headers.referer : undefined,
      trustedHosts,
      reqHost,
      config.isProd,
    );
    const originState = isAllowedOriginOrReferer(
      typeof req.headers.origin === 'string' ? req.headers.origin : undefined,
      trustedHosts,
      reqHost,
      config.isProd,
    );
    const fetchSite = String(req.headers['sec-fetch-site'] ?? '').trim().toLowerCase();

    const blockedByReferer = refererState === 'blocked';
    const blockedByOrigin = originState === 'blocked';
    const blockedByFetchSite = fetchSite === 'cross-site';

    if (blockedByReferer || blockedByOrigin || blockedByFetchSite) {
      recordSecurityStrike(clientIp(req), 'hotlink_flood', req.originalUrl || req.path, {
        threshold: config.intrusionQuarantineThreshold,
      });
      res.setHeader('Cache-Control', 'no-store');
      res.status(403).json({
        error: {
          code: 'HOTLINK_BLOCKED',
          message: 'Không cho phép nhúng hoặc tải tài nguyên trái phép từ tên miền khác',
        },
      });
      return;
    }

    // If caller presented HMAC signed media params (`?exp=...&sig=...`), enforce constant-time validation
    const q = req.query as Record<string, unknown>;
    if (q && (q.sig !== undefined || q.exp !== undefined)) {
      const check = verifyMediaSignature(
        req.originalUrl || req.baseUrl + req.path,
        {
          exp: typeof q.exp === 'string' || typeof q.exp === 'number' ? q.exp : null,
          sig: typeof q.sig === 'string' ? q.sig : null,
          uid: typeof q.uid === 'string' ? q.uid : null,
        },
        config.mediaSigningSecret,
      );
      if (!check.ok) {
        res.setHeader('Cache-Control', 'no-store');
        res.status(403).json({
          error: {
            code: 'INVALID_MEDIA_SIGNATURE',
            message: check.reason === 'expired' ? 'Liên kết media đã hết hạn' : 'Chữ ký truy cập media không hợp lệ',
          },
        });
        return;
      }
    }

    next();
  };
}
