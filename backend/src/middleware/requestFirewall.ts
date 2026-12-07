/**
 * Active Application Firewall, Prototype-Pollution Stripper & IDS Shield
 *
 * Runs BEFORE database-touching routes to drop exploit scanners, SQLi/XSS URL
 * probes, path-traversal attempts, form-CSRF payloads, and prototype pollution
 * payloads at zero database cost.
 */
import type { NextFunction, Request, Response } from 'express';
import { clientIp } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';

const DANGEROUS_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

/** Classic secret/CMS/scanner paths that no legitimate DNK Radio client ever requests. */
const SCANNER_PATH_RE =
  /(?:^|\/)(?:\.env(?:\.[^/]*)?|\.git(?:\/|$)|\.svn(?:\/|$)|\.hg(?:\/|$)|\.htaccess|\.htpasswd|wp-admin(?:\/|$)|wp-login\.php|wp-includes(?:\/|$)|xmlrpc\.php|phpmyadmin(?:\/|$)|adminer(?:\.php)?|cgi-bin(?:\/|$)|actuator(?:\/|$)|vendor\/phpunit|etc\/passwd|proc\/self|web\.config|server-status|boaform|HNAP1)(?:$|\/|\?)/i;

const TRAVERSAL_OR_NULL_RE =
  /(?:^|[\\/])\.\.(?:[\\/]|$)|\\|\x00|%00|%5c|%255c|%2e%2e|\.%2e|%2e\.|%252e/i;

const URL_INJECTION_PROBE_RE =
  /(?:\bunion\s+(?:all\s+)?select\b|\bpg_sleep\s*\(|\bsleep\s*\(\s*\d|\bbenchmark\s*\(|\bwaitfor\s+delay\b|\binformation_schema\b|<\s*script\b|javascript\s*:)/i;

const SCANNER_UA_RE =
  /\b(sqlmap|nikto|nmap|masscan|nuclei|wpscan|dirbuster|gobuster|ffuf|acunetix|netsparker|zgrab|nessus|openvas|havij|hydra)\b/i;

interface StrikeRecord {
  strikes: number;
  windowStart: number;
  blockedUntil: number;
}

const STRIKE_WINDOW_MS = 5 * 60 * 1000;
const QUARANTINE_MS = 15 * 60 * 1000;
const MAX_STRIKES_BEFORE_QUARANTINE = 8;

/** Recursively removes prototype-pollution keys from parsed JSON / query objects. */
export function stripDangerousKeys(value: unknown, depth = 0): void {
  if (depth > 16 || value === null || typeof value !== 'object') return;
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i += 1) {
      stripDangerousKeys(value[i], depth + 1);
    }
    return;
  }
  const obj = value as Record<string, unknown>;
  for (const key of Object.keys(obj)) {
    if (DANGEROUS_KEYS.has(key)) {
      delete obj[key];
      continue;
    }
    stripDangerousKeys(obj[key], depth + 1);
  }
}

export function createPrototypePollutionGuard() {
  return (req: Request, _res: Response, next: NextFunction): void => {
    if (req.body && typeof req.body === 'object' && !Buffer.isBuffer(req.body)) {
      stripDangerousKeys(req.body);
    }
    if (req.query && typeof req.query === 'object') {
      stripDangerousKeys(req.query);
    }
    next();
  };
}

export function createIntrusionFirewall() {
  const ipStrikes = new Map<string, StrikeRecord>();

  function recordStrike(ip: string, reason: string, reqPath: string): { quarantined: boolean; strikes: number } {
    const now = Date.now();
    const existing = ipStrikes.get(ip);
    const rec: StrikeRecord =
      existing && now - existing.windowStart < STRIKE_WINDOW_MS
        ? existing
        : { strikes: 0, windowStart: now, blockedUntil: 0 };
    rec.strikes += 1;
    let quarantined = false;
    if (rec.strikes >= MAX_STRIKES_BEFORE_QUARANTINE) {
      rec.blockedUntil = now + QUARANTINE_MS;
      quarantined = true;
      logger.warn('waf_ip_quarantined', { ip, strikes: rec.strikes, reason, path: reqPath.slice(0, 120) });
    } else {
      logger.warn('waf_probe_blocked', { ip, strikes: rec.strikes, reason, path: reqPath.slice(0, 120) });
    }
    ipStrikes.set(ip, rec);
    if (ipStrikes.size > 10_000) {
      for (const [k, v] of ipStrikes) {
        if (now - v.windowStart > QUARANTINE_MS && v.blockedUntil < now) ipStrikes.delete(k);
      }
      if (ipStrikes.size > 10_000) ipStrikes.clear();
    }
    return { quarantined, strikes: rec.strikes };
  }

  return (req: Request, res: Response, next: NextFunction): void => {
    const ip = clientIp(req);
    const now = Date.now();
    const existing = ipStrikes.get(ip);
    if (existing && existing.blockedUntil > now) {
      res.setHeader('Retry-After', String(Math.ceil((existing.blockedUntil - now) / 1000)));
      res.status(403).json({
        error: { code: 'WAF_BLOCKED', message: 'Địa chỉ IP tạm thời bị tường lửa chặn do hành vi dò quét bất thường' },
      });
      return;
    }

    const rawUrl = req.originalUrl || req.url || '';
    let decodedUrl = rawUrl;
    try {
      // Pass 1 must be valid URI encoding (malformed % sequences fail closed with 400).
      decodedUrl = decodeURIComponent(rawUrl);
    } catch {
      recordStrike(ip, 'malformed_uri_encoding', rawUrl);
      res.status(400).json({ error: { code: 'BAD_REQUEST', message: 'Đường dẫn yêu cầu không hợp lệ' } });
      return;
    }
    // Passes 2-3 catch double/triple-encoded traversal (`%252e%252e%252f`, `%255c`)
    // without rejecting legitimate single-encoded `%25` (literal `%`) in search queries.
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
      recordStrike(ip, 'scanner_user_agent', req.path);
      res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Yêu cầu bị từ chối bởi tường lửa bảo mật' } });
      return;
    }

    if (TRAVERSAL_OR_NULL_RE.test(rawUrl) || TRAVERSAL_OR_NULL_RE.test(decodedUrl)) {
      recordStrike(ip, 'path_traversal_probe', req.path);
      res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Đường dẫn không hợp lệ' } });
      return;
    }

    if (SCANNER_PATH_RE.test(req.path) || SCANNER_PATH_RE.test(decodedUrl)) {
      recordStrike(ip, 'secret_or_cms_probe', req.path);
      res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tài nguyên' } });
      return;
    }

    if (URL_INJECTION_PROBE_RE.test(decodedUrl)) {
      recordStrike(ip, 'url_injection_probe', req.path);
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
    if (req.path === '/media' || req.path.startsWith('/media/')) {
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
    if (!ct.includes('application/json')) {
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
    if (fetchSite === 'cross-site' && allowedOrigins && allowedOrigins.length > 0) {
      if (!origin || !allowedOrigins.includes(origin)) {
        res.status(403).json({
          error: { code: 'FORBIDDEN_ORIGIN', message: 'Nguồn truy cập Admin Portal không nằm trong danh sách cho phép' },
        });
        return;
      }
    }
    next();
  };
}
