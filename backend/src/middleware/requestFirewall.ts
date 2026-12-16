/**
 * Active Application Firewall, Deep-JSON/Prototype-Pollution/HPP Guard & IDS Shield
 *
 * Runs BEFORE database-touching routes to drop exploit scanners, SQLi/XSS URL
 * probes, path-traversal attempts, form-CSRF payloads, deep JSON nesting bombs,
 * prototype pollution payloads, and HTTP Parameter Pollution at zero DB cost.
 */
import type { NextFunction, Request, Response } from 'express';
import { clientIp } from '../lib/http.ts';
import { checkIpQuarantine, recordSecurityStrike } from '../services/intrusionGuard.ts';

const DANGEROUS_KEYS = new Set(['__proto__', 'constructor', 'prototype']);
const MAX_JSON_NESTING_DEPTH = 16;

/** Query parameter keys legitimately allowed to appear multiple times as arrays. */
const MULTI_VALUE_QUERY_ALLOWLIST = new Set(['tag', 'tags', 'ids', 'filter']);

/** Classic secret/CMS/scanner paths that no legitimate DNK Radio client ever requests. */
const SCANNER_PATH_RE =
  /(?:^|\/)(?:\.env(?:\.[^/]*)?|\.git(?:\/|$)|\.svn(?:\/|$)|\.hg(?:\/|$)|\.htaccess|\.htpasswd|wp-admin(?:\/|$)|wp-login\.php|wp-includes(?:\/|$)|xmlrpc\.php|phpmyadmin(?:\/|$)|adminer(?:\.php)?|cgi-bin(?:\/|$)|actuator(?:\/|$)|vendor\/phpunit|etc\/passwd|proc\/self|web\.config|server-status|boaform|HNAP1)(?:$|\/|\?)/i;

const TRAVERSAL_OR_NULL_RE =
  /(?:^|[\\/])\.\.(?:[\\/]|$)|\\|\x00|%00|%5c|%255c|%2e%2e|\.%2e|%2e\.|%252e/i;

const URL_INJECTION_PROBE_RE =
  /(?:\bunion\s+(?:all\s+)?select\b|\bpg_sleep\s*\(|\bsleep\s*\(\s*\d|\bbenchmark\s*\(|\bwaitfor\s+delay\b|\binformation_schema\b|<\s*script\b|javascript\s*:)/i;

const SCANNER_UA_RE =
  /\b(sqlmap|nikto|nmap|masscan|nuclei|wpscan|dirbuster|gobuster|ffuf|acunetix|netsparker|zgrab|nessus|openvas|havij|hydra)\b/i;

interface InspectResult {
  foundPollution: boolean;
  exceededDepth: boolean;
}

/**
 * Recursively inspects AND strips prototype-pollution keys while measuring JSON nesting depth.
 */
export function inspectAndSanitizeObject(value: unknown, depth = 0): InspectResult {
  if (depth > MAX_JSON_NESTING_DEPTH) {
    return { foundPollution: false, exceededDepth: true };
  }
  if (value === null || typeof value !== 'object') {
    return { foundPollution: false, exceededDepth: false };
  }
  let foundPollution = false;
  let exceededDepth = false;

  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i += 1) {
      const sub = inspectAndSanitizeObject(value[i], depth + 1);
      if (sub.foundPollution) foundPollution = true;
      if (sub.exceededDepth) exceededDepth = true;
    }
    return { foundPollution, exceededDepth };
  }

  const obj = value as Record<string, unknown>;
  for (const key of Object.keys(obj)) {
    if (DANGEROUS_KEYS.has(key)) {
      foundPollution = true;
      delete obj[key];
      continue;
    }
    const sub = inspectAndSanitizeObject(obj[key], depth + 1);
    if (sub.foundPollution) foundPollution = true;
    if (sub.exceededDepth) exceededDepth = true;
  }
  return { foundPollution, exceededDepth };
}

/** Recursively removes prototype-pollution keys from parsed JSON / query objects. */
export function stripDangerousKeys(value: unknown, depth = 0): void {
  inspectAndSanitizeObject(value, depth);
}

/**
 * Blocks Deep JSON Nesting (> 16 levels), Prototype Pollution (`__proto__`/`constructor`/`prototype`),
 * and HTTP Parameter Pollution (duplicate single-value query parameters).
 */
export function createPrototypePollutionGuard(quarantineThreshold = 8) {
  return (req: Request, res: Response, next: NextFunction): void => {
    const ip = clientIp(req);

    // 1. Query inspection: Prototype Pollution + HTTP Parameter Pollution (HPP)
    if (req.query && typeof req.query === 'object') {
      const q = req.query as Record<string, unknown>;
      for (const [key, val] of Object.entries(q)) {
        if (DANGEROUS_KEYS.has(key)) {
          delete q[key];
          recordSecurityStrike(ip, 'prototype_pollution', req.path, { threshold: quarantineThreshold });
          res.status(400).json({
            error: { code: 'PROTOTYPE_POLLUTION_BLOCKED', message: 'Tham số yêu cầu không hợp lệ' },
          });
          return;
        }
        if (Array.isArray(val) && !MULTI_VALUE_QUERY_ALLOWLIST.has(key.toLowerCase())) {
          recordSecurityStrike(ip, 'hpp_probe', req.path, { threshold: quarantineThreshold });
          res.status(400).json({
            error: { code: 'HPP_BLOCKED', message: 'Phát hiện tham số truy vấn trùng lặp không hợp lệ' },
          });
          return;
        }
      }
      const qRes = inspectAndSanitizeObject(q);
      if (qRes.foundPollution) {
        recordSecurityStrike(ip, 'prototype_pollution', req.path, { threshold: quarantineThreshold });
        res.status(400).json({
          error: { code: 'PROTOTYPE_POLLUTION_BLOCKED', message: 'Tham số yêu cầu không hợp lệ' },
        });
        return;
      }
    }

    // 2. JSON Body inspection: Prototype Pollution + Deep JSON Nesting (> 16)
    if (req.body && typeof req.body === 'object' && !Buffer.isBuffer(req.body)) {
      const bodyRes = inspectAndSanitizeObject(req.body);
      if (bodyRes.foundPollution) {
        recordSecurityStrike(ip, 'prototype_pollution', req.path, { threshold: quarantineThreshold });
        res.status(400).json({
          error: { code: 'PROTOTYPE_POLLUTION_BLOCKED', message: 'Dữ liệu JSON chứa khóa không được phép' },
        });
        return;
      }
      if (bodyRes.exceededDepth) {
        recordSecurityStrike(ip, 'json_depth_exceeded', req.path, { threshold: quarantineThreshold });
        res.status(400).json({
          error: { code: 'JSON_DEPTH_EXCEEDED', message: 'Cấu trúc JSON lồng nhau quá sâu (tối đa 16 cấp)' },
        });
        return;
      }
    }

    next();
  };
}

export function createIntrusionFirewall(quarantineThreshold = 8) {
  return (req: Request, res: Response, next: NextFunction): void => {
    const ip = clientIp(req);
    const lowerPath = (req.path || '').toLowerCase();
    const isHealthOrPortal =
      lowerPath === '/health/live' ||
      lowerPath === '/health/ready' ||
      lowerPath === '/api/v1/health' ||
      lowerPath.startsWith('/api/v1/admin-portal/security-fortress');

    if (!isHealthOrPortal) {
      const q = checkIpQuarantine(ip);
      if (q.quarantined) {
        res.setHeader('Retry-After', String(q.retryAfterSec));
        res.status(403).json({
          error: {
            code: 'IP_QUARANTINED',
            message: 'Địa chỉ IP tạm thời bị cách ly bởi hệ thống phòng thủ APT do phát hiện nhiều hành vi tấn công',
          },
        });
        return;
      }
    }

    const rawUrl = req.originalUrl || req.url || '';
    let decodedUrl = rawUrl;
    try {
      decodedUrl = decodeURIComponent(rawUrl);
    } catch {
      recordSecurityStrike(ip, 'traversal_probe', rawUrl, { threshold: quarantineThreshold });
      res.status(400).json({ error: { code: 'BAD_REQUEST', message: 'Đường dẫn yêu cầu không hợp lệ' } });
      return;
    }
    for (let pass = 0; pass < 2; pass += 1) {
      try {
        const nextDecoded = decodeURIComponent(decodedUrl);
        if (nextDecoded === decodedUrl) break;
        decodedUrl = nextDecoded;
      } catch {
        break;
      }
    }

    const ua = String(req.headers['user-agent'] ?? '');
    if (SCANNER_UA_RE.test(ua)) {
      recordSecurityStrike(ip, 'scanner_probe', req.path, { threshold: quarantineThreshold });
      res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Yêu cầu bị từ chối bởi tường lửa bảo mật' } });
      return;
    }

    // Block HTTP method/path override header smuggling (used to bypass WAFs/ACLs/CORS)
    if (
      req.headers['x-http-method-override'] !== undefined ||
      req.headers['x-method-override'] !== undefined ||
      req.headers['x-original-url'] !== undefined ||
      req.headers['x-rewrite-url'] !== undefined
    ) {
      recordSecurityStrike(ip, 'header_smuggling_probe', req.path, { threshold: quarantineThreshold });
      res.status(400).json({ error: { code: 'HEADER_SMUGGLING_BLOCKED', message: 'Header ghi đè phương thức/đường dẫn bị chặn' } });
      return;
    }

    if (TRAVERSAL_OR_NULL_RE.test(rawUrl) || TRAVERSAL_OR_NULL_RE.test(decodedUrl)) {
      recordSecurityStrike(ip, 'traversal_probe', req.path, { threshold: quarantineThreshold });
      res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Đường dẫn không hợp lệ' } });
      return;
    }

    if (SCANNER_PATH_RE.test(req.path) || SCANNER_PATH_RE.test(decodedUrl)) {
      recordSecurityStrike(ip, 'scanner_probe', req.path, { threshold: quarantineThreshold });
      res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tài nguyên' } });
      return;
    }

    if (URL_INJECTION_PROBE_RE.test(decodedUrl)) {
      recordSecurityStrike(ip, 'url_injection_probe', req.path, { threshold: quarantineThreshold });
      res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Yêu cầu chứa mẫu tấn công bị chặn' } });
      return;
    }

    next();
  };
}

/**
 * Enforces `application/json` on mutating `/api/v1/*` requests (except `/media`
 * multipart uploads and empty-body POSTs) to eliminate classic HTML-form CSRF.
 */
export function createJsonContentTypeGuard() {
  return (req: Request, res: Response, next: NextFunction): void => {
    if (req.method !== 'POST' && req.method !== 'PUT' && req.method !== 'PATCH') {
      next();
      return;
    }
    const lowerPath = (req.path || '').toLowerCase();
    if (lowerPath === '/media' || lowerPath.startsWith('/media/')) {
      next();
      return;
    }
    const contentLength = Number(req.headers['content-length'] ?? 0);
    const hasTransferEncoding = typeof req.headers['transfer-encoding'] === 'string' && req.headers['transfer-encoding'].length > 0;
    if (contentLength === 0 && !hasTransferEncoding) {
      next();
      return;
    }
    const ct = String(req.headers['content-type'] ?? '').toLowerCase();
    const isLivekitWebhook = (req.path ?? '').toLowerCase() === '/rtc/livekit/webhook';
    if (!ct.includes('application/json') && !(isLivekitWebhook && ct.includes('application/webhook+json'))) {
      res.status(415).json({
        error: { code: 'UNSUPPORTED_MEDIA_TYPE', message: 'API chỉ chấp nhận Content-Type: application/json' },
      });
      return;
    }
    next();
  };
}

/**
 * Blocks cross-site browser requests to `/api/v1/admin-portal/*` unless the
 * caller's Origin matches the explicit allowlist (e.g. `https://admin.dunukha.store`).
 */
export function createAdminOriginGuard(allowedOrigins: string[] | null) {
  return (req: Request, res: Response, next: NextFunction): void => {
    const fetchSite = String(req.headers['sec-fetch-site'] ?? '').toLowerCase();
    const origin = typeof req.headers.origin === 'string' ? req.headers.origin.trim() : '';
    if (allowedOrigins && allowedOrigins.length > 0) {
      const hasUntrustedOrigin = origin.length > 0 && !allowedOrigins.includes(origin);
      const crossSiteUntrusted = fetchSite === 'cross-site' && (!origin || !allowedOrigins.includes(origin));
      if (hasUntrustedOrigin || crossSiteUntrusted) {
        recordSecurityStrike(clientIp(req), 'forged_jwt_or_admin_probe', req.path);
        res.status(403).json({
          error: { code: 'FORBIDDEN_ORIGIN', message: 'Nguồn truy cập Admin Portal không nằm trong danh sách cho phép' },
        });
        return;
      }
    }
    next();
  };
}
