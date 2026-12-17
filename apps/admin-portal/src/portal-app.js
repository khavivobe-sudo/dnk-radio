/**
 * Pure Logic + Zero-XSS Executive Browser Controller
 * DNK Radio Standalone Zero-Trust Admin Portal
 */

export const PRODUCTION_API_ORIGIN = 'https://app.dunukha.store';
export const TRUSTED_PRODUCTION_API_ORIGINS = Object.freeze([
  PRODUCTION_API_ORIGIN,
  'https://api.dnkradio.app',
]);
export const PORTAL_FETCH_TIMEOUT_MS = 15_000;
export const PORTAL_LOGOUT_TIMEOUT_MS = 5_000;

export const ADMIN_MAX_SINGLE_DIAMOND_GRANT = 500_000;
export const ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL = 2_000_000;
export const ADMIN_MAX_SINGLE_DIAMOND_DEDUCT = 1_000_000;

export function formatFortressTelemetrySummary(snapshot) {
  const shields = snapshot?.shields || {};
  const intrusion = snapshot?.intrusion || {};
  const antiLeech = snapshot?.antiLeech24h || {};
  const uploadMb = Number(antiLeech.uploadsBytes || 0) / (1024 * 1024);
  return {
    activeQuarantined: Number(intrusion.activeQuarantinedCount || 0),
    totalStrikes: Number(intrusion.totalStrikesRecorded || 0),
    uploadsCount24h: Number(antiLeech.uploadsCount || 0),
    uploadsMb24h: `${uploadMb.toFixed(2)} MB`,
    signupsCount24h: Number(antiLeech.signupsCount || 0),
    uniqueSignupIps24h: Number(antiLeech.uniqueSignupIps || 0),
    edgeOriginLockArmed: Boolean(shields.edgeOriginLockArmed),
    turnstileArmed: Boolean(shields.turnstileArmed),
    antiHotlinkActive: Boolean(shields.antiHotlinkActive),
    deepJsonGuardActive: Boolean(shields.deepJsonAndHppGuardActive),
  };
}

export function isDecoupledProductionHost(hostname) {
  return /(?:^|\.)dunukha\.store$|\.workers\.dev$|\.pages\.dev$/i.test(String(hostname || '').trim());
}

/**
 * Strict API base validator preventing Staff Admin credential/TOTP phishing to untrusted origins.
 * - On production decoupled hosts (admin.dunukha.store, *.workers.dev, *.pages.dev): ONLY official DNK API origins.
 * - On HTTPS self-hosted origins: official DNK API origins or exact same HTTPS origin.
 * - On local loopback development (http://localhost / http://127.0.0.1): official DNK API origins or loopback.
 */
export function validatePortalApiBase(raw, pageLoc = null) {
  const trimmed = String(raw || '').trim().replace(/\/+$/, '');
  if (!trimmed || /[\u0000-\u001f\u007f]/.test(trimmed)) return null;
  let parsed;
  try {
    parsed = new URL(trimmed);
  } catch {
    return null;
  }
  if (parsed.username || parsed.password) return null;
  if ((parsed.pathname && parsed.pathname !== '/') || parsed.search || parsed.hash) return null;

  const loc =
    pageLoc ||
    (typeof window !== 'undefined' && window.location
      ? {
          protocol: window.location.protocol,
          hostname: window.location.hostname,
          origin: window.location.origin,
        }
      : { protocol: 'http:', hostname: 'localhost', origin: 'http://localhost:8080' });

  const pageProtocol = String(loc.protocol || '');
  const pageHostname = String(loc.hostname || '');
  const pageOrigin = String(loc.origin || '');
  const isLoopbackTarget = parsed.hostname === 'localhost' || parsed.hostname === '127.0.0.1';
  const isLoopbackPage = pageHostname === 'localhost' || pageHostname === '127.0.0.1';
  const onDecoupledProd = isDecoupledProductionHost(pageHostname);

  if (parsed.protocol === 'https:') {
    if (TRUSTED_PRODUCTION_API_ORIGINS.includes(parsed.origin)) {
      return parsed.origin;
    }
    if (!onDecoupledProd && pageProtocol === 'https:' && parsed.origin === pageOrigin) {
      return parsed.origin;
    }
    return null;
  }

  if (parsed.protocol === 'http:' && isLoopbackTarget && !onDecoupledProd && pageProtocol !== 'https:' && isLoopbackPage) {
    return parsed.origin;
  }

  return null;
}

/**
 * Strips stack traces / multi-line internal error details and bounds display length.
 */
export function sanitizeClientErrorMessage(rawMessage, fallback = 'Thao tác thất bại') {
  const text = String(rawMessage || '')
    .split(/\r?\n/)[0]
    .replace(/\s+at\s+\S+.*$/i, '')
    .trim();
  if (!text) return fallback;
  return text.length > 260 ? `${text.slice(0, 257)}...` : text;
}

/**
 * Bounded fetch wrapper with AbortSignal.timeout to prevent hung admin UI requests.
 */
export async function fetchWithTimeout(url, opts = {}, timeoutMs = PORTAL_FETCH_TIMEOUT_MS, fetchImpl = fetch) {
  const safeTimeout = Math.max(1_000, Math.min(60_000, Number(timeoutMs) || PORTAL_FETCH_TIMEOUT_MS));
  const signal =
    typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function'
      ? AbortSignal.timeout(safeTimeout)
      : undefined;
  let controller = null;
  let timerId = null;
  let activeSignal = signal;

  if (!activeSignal && typeof AbortController !== 'undefined') {
    controller = new AbortController();
    activeSignal = controller.signal;
    timerId = setTimeout(() => controller.abort(new DOMException('Request timeout', 'TimeoutError')), safeTimeout);
  }

  try {
    return await fetchImpl(url, {
      ...opts,
      signal: activeSignal,
    });
  } catch (err) {
    const errName = String(err?.name || '');
    if (errName === 'TimeoutError' || errName === 'AbortError') {
      const timeoutErr = new Error(
        `Máy chủ API phản hồi quá hạn (${Math.round(safeTimeout / 1000)} giây) — vui lòng thử lại.`,
      );
      timeoutErr.code = 'REQUEST_TIMEOUT';
      throw timeoutErr;
    }
    const netErr = new Error('Không thể kết nối tới máy chủ API quản trị — vui lòng kiểm tra mạng.');
    netErr.code = 'NETWORK_ERROR';
    throw netErr;
  } finally {
    if (timerId !== null) clearTimeout(timerId);
  }
}

/**
 * Validates admin diamond grant/deduct input against the backend Financial Circuit Breaker limits.
 */
export function validateDiamondGrantAmount(rawAmount) {
  const amount = Number(rawAmount);
  if (!Number.isInteger(amount) || amount === 0) {
    return { ok: false, error: 'Số Kim Cương phải là số nguyên khác 0.' };
  }
  if (amount > ADMIN_MAX_SINGLE_DIAMOND_GRANT) {
    return {
      ok: false,
      error: `Vượt hạn mức cầu chì an toàn: tối đa ${ADMIN_MAX_SINGLE_DIAMOND_GRANT.toLocaleString('vi-VN')} 💎 mỗi lần cấp (giới hạn 24h: ${ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL.toLocaleString('vi-VN')} 💎).`,
    };
  }
  if (amount < -ADMIN_MAX_SINGLE_DIAMOND_DEDUCT) {
    return {
      ok: false,
      error: `Số Kim Cương thu hồi mỗi lần tối đa ${ADMIN_MAX_SINGLE_DIAMOND_DEDUCT.toLocaleString('vi-VN')} 💎.`,
    };
  }
  return { ok: true, amount };
}

/**
 * Returns consistent Vietnamese display metadata for KYC 18+ statuses.
 */
export function formatKycStatusMeta(status) {
  const normalized = String(status || 'unverified').toLowerCase();
  if (normalized === 'verified') {
    return { label: 'KYC 18+ ✓', fullLabel: 'Đã xác minh KYC 18+', variant: 'emerald' };
  }
  if (normalized === 'pending') {
    return { label: 'KYC Chờ duyệt', fullLabel: 'Chờ Staff xét duyệt KYC 18+', variant: 'amber' };
  }
  if (normalized === 'rejected') {
    return { label: 'KYC Từ chối', fullLabel: 'Hồ sơ KYC 18+ đã bị từ chối', variant: 'crimson' };
  }
  return { label: 'Chưa KYC', fullLabel: 'Chưa nộp hồ sơ KYC 18+', variant: 'muted' };
}

/**
 * Builds and validates a payload for POST /api/v1/admin-portal/members/:id/kyc/review.
 * Accepts 'approve'/'verified' or 'reject'/'rejected' and maps cleanly to backend schema ('verified' | 'rejected').
 */
export function buildKycReviewPayload(rawDecision, rawReason) {
  const normalized = String(rawDecision || '').trim().toLowerCase();
  let decision = null;
  if (normalized === 'approve' || normalized === 'verified') {
    decision = 'verified';
  } else if (normalized === 'reject' || normalized === 'rejected') {
    decision = 'rejected';
  }
  if (!decision) {
    return { ok: false, error: 'Quyết định xét duyệt KYC không hợp lệ.' };
  }
  const reason = String(rawReason ?? '').trim();
  if (reason.length < 3) {
    return { ok: false, error: 'Lý do xét duyệt KYC bắt buộc tối thiểu 3 ký tự.' };
  }
  if (reason.length > 500) {
    return { ok: false, error: 'Lý do xét duyệt KYC không được vượt quá 500 ký tự.' };
  }
  return { ok: true, payload: { decision, reason } };
}

/**
 * Translates server-side SHA-256 audit chain failure codes into clear Vietnamese diagnostics.
 */
export function describeAuditChainFailureReason(reason) {
  switch (reason) {
    case 'prev_hash_mismatch':
      return 'Sai liên kết prev_hash giữa các bản ghi';
    case 'entry_hash_mismatch':
      return 'Sai mã băm SHA-256 nội dung bản ghi';
    case 'corrupt_metadata_json':
      return 'Lỗi cấu trúc metadata_json';
    default:
      return reason ? String(reason) : 'Không rõ nguyên nhân';
  }
}

/**
 * Formats platform breakdown for live connected/logged-in users (Web App vs Mobile App).
 */
export function formatOnlinePlatformSummary(data) {
  const total = Math.max(0, Number(data?.onlineUsersTotal ?? 0) || 0);
  const web = Math.max(0, Number(data?.onlineWebUsers ?? 0) || 0);
  const mobile = Math.max(0, Number(data?.onlineMobileUsers ?? 0) || 0);
  const android = Math.max(0, Number(data?.onlineAndroidUsers ?? 0) || 0);
  const ios = Math.max(0, Number(data?.onlineIosUsers ?? 0) || 0);
  const sockets = Math.max(0, Number(data?.activeSocketsTotal ?? 0) || 0);
  return {
    total,
    web,
    mobile,
    android,
    ios,
    sockets,
    totalPill: `${total.toLocaleString('vi-VN')} đang kết nối`,
    webPill: `Web App: ${web.toLocaleString('vi-VN')}`,
    mobilePill: `App: ${mobile.toLocaleString('vi-VN')}${android > 0 || ios > 0 ? ` (Android ${android} · iOS ${ios})` : ''}`,
    kpiSub: `Web App: ${web.toLocaleString('vi-VN')} · App: ${mobile.toLocaleString('vi-VN')} · ${sockets.toLocaleString('vi-VN')} kết nối socket`,
  };
}

/**
 * Combines Server-side full-table SHA-256 verification and Client-side Web Crypto verification into one dual verdict.
 */
export function combineAuditVerificationVerdicts(serverResult, clientResult) {
  const clientChecked = Number(clientResult?.checked ?? 0);
  const clientValid = Boolean(clientResult?.valid);
  const client = clientValid
    ? {
        state: 'ok',
        badgeText: 'Hợp lệ',
        badgeVariant: 'emerald',
        detailText: `Web Crypto API (SHA-256) đã xác minh độc lập ${clientChecked.toLocaleString('vi-VN')} bản ghi tải về trình duyệt — toàn vẹn 100%.`,
      }
    : {
        state: 'fail',
        badgeText: 'Sai lệch SHA-256',
        badgeVariant: 'crimson',
        detailText: `Web Crypto API phát hiện sai lệch SHA-256 tại bản ghi ${clientResult?.brokenAtId || 'không xác định'}!`,
      };

  let server;
  if (serverResult?.error) {
    server = {
      state: 'warn',
      badgeText: 'Không thể kết nối',
      badgeVariant: 'amber',
      detailText: `Không thể gọi kiểm định máy chủ (/audit-logs/verify): ${serverResult.error}`,
    };
  } else if (serverResult?.ok === true) {
    const serverChecked = Number(serverResult.checkedCount ?? 0);
    server = {
      state: 'ok',
      badgeText: 'Hợp lệ toàn bảng',
      badgeVariant: 'emerald',
      detailText: `Máy chủ đã quét toàn bộ bảng admin_audit_logs từ GENESIS_AUDIT_HASH: ${serverChecked.toLocaleString('vi-VN')} bản ghi toàn vẹn tuyệt đối.`,
    };
  } else {
    const serverChecked = Number(serverResult?.checkedCount ?? 0);
    const reasonVi = describeAuditChainFailureReason(serverResult?.reason);
    server = {
      state: 'fail',
      badgeText: 'Phát hiện can thiệp',
      badgeVariant: 'crimson',
      detailText: `CẢNH BÁO: Chuỗi CSDL bị phá vỡ tại bản ghi ${serverResult?.brokenAtId || 'không xác định'} (${reasonVi}; tổng quét ${serverChecked.toLocaleString('vi-VN')} bản ghi).`,
    };
  }

  let overallState = 'ok';
  let summaryText = `TOÀN VẸN KÉP TUYỆT ĐỐI: Máy chủ đã xác minh toàn bảng (${Number(serverResult?.checkedCount ?? 0).toLocaleString('vi-VN')} bản ghi) · Trình duyệt Web Crypto đã xác minh độc lập (${clientChecked.toLocaleString('vi-VN')} bản ghi).`;
  if (server.state === 'fail' || client.state === 'fail') {
    overallState = 'fail';
    const brokenTargets = [
      server.state === 'fail' ? `Server:${serverResult?.brokenAtId || '?'}` : null,
      client.state === 'fail' ? `Client:${clientResult?.brokenAtId || '?'}` : null,
    ]
      .filter(Boolean)
      .join(' · ');
    summaryText = `PHÁT HIỆN CAN THIỆP CHUỖI SHA-256 (${brokenTargets}) — Kiểm tra chi tiết hai thẻ bên dưới ngay lập tức!`;
  } else if (server.state === 'warn') {
    overallState = 'warn';
    summaryText = `CẢNH BÁO MỘT PHẦN: Trình duyệt Web Crypto xác minh hợp lệ (${clientChecked.toLocaleString('vi-VN')} bản ghi), nhưng kiểm định máy chủ toàn bảng chưa hoàn tất.`;
  }

  return {
    state: overallState,
    bannerClass: `verdict-banner verdict-${overallState}`,
    summaryText,
    server,
    client,
  };
}

export const SIGNATURE_3D_GIFTS = Object.freeze([
  {
    code: 'cafe_sua_da',
    name: 'Cà phê Sữa Đá',
    diamonds: 10,
    renderer: 'PAG (< 150 KB)',
    vapx: 'Không (Combo Sticker góc màn hình)',
    budget: '< 150 KB · R2 CDN $0 egress',
  },
  {
    code: 'dia_than_vinyl',
    name: 'Đĩa Nhạc Vinyl Phát Sáng',
    diamonds: 99,
    renderer: 'PAG (< 500 KB)',
    vapx: 'Vòng sáng xoay quanh ghế DJ (4s)',
    budget: '< 500 KB · R2 CDN $0 egress',
  },
  {
    code: 'phao_hoa_sai_gon',
    name: 'Pháo Hoa Đêm Sài Gòn',
    diamonds: 499,
    renderer: 'VAP MP4 H.264 Alpha + AAC',
    vapx: 'Bung nửa màn hình + rung Haptic nhẹ',
    budget: '~1.5 MB · Preload R2',
  },
  {
    code: 'sieu_xe_neon',
    name: 'Siêu Xe Thể Thao Neon',
    diamonds: 1999,
    renderer: 'VAP MP4 + VAPX + AAC',
    vapx: 'Chèn trực tiếp [sender_avatar] & [sender_name] lên thân xe 3D',
    budget: '~3.0 MB · Preload R2 + Hàng đợi GPU tuần tự',
  },
  {
    code: 'rong_anh_sang',
    name: 'Rồng Ánh Sáng / Lâu Đài Radio',
    diamonds: 4999,
    renderer: 'VAP MP4 Toàn màn hình + Spatial Audio',
    vapx: 'Thông báo chạy ngang toàn ứng dụng kéo người nghe về phòng',
    budget: '~4.5 MB · Preload R2 + Hàng đợi GPU tuần tự',
  },
]);

export const IAP_UNIT_ECONOMICS_TABLE = Object.freeze([
  { pkg: 'Gói Khởi Đầu', vnd: 20_000, diamonds: 135 },
  { pkg: 'Gói Chuẩn Phổ Thông', vnd: 100_000, diamonds: 700 },
  { pkg: 'Gói Fan Cứng', vnd: 500_000, diamonds: 3_600 },
  { pkg: 'Gói Đại Gia Radio', vnd: 2_000_000, diamonds: 14_800 },
]);

export function computeRowEconomics(vnd, diamonds) {
  const djPayout = diamonds * 50;
  const net30 = Math.round(vnd * 0.7) - djPayout;
  const net15 = Math.round(vnd * 0.85) - djPayout;
  const pct30 = ((net30 / (vnd * 0.7)) * 100).toFixed(1);
  const pct15 = ((net15 / (vnd * 0.85)) * 100).toFixed(1);
  return { djPayout, net30, net15, pct30, pct15 };
}

/**
 * Verifies cryptographic SHA-256 linkage (`prevHash -> entryHash`) across ordered audit records.
 */
export async function verifyAuditHashChain(entries) {
  if (!Array.isArray(entries) || entries.length === 0) {
    return { valid: true, checked: 0, brokenAtId: null };
  }
  const ordered = [...entries].sort((a, b) => Number(a.seqNo ?? a.createdAt) - Number(b.seqNo ?? b.createdAt));
  for (let i = 0; i < ordered.length; i++) {
    const cur = ordered[i];
    if (i > 0 && cur.prevHash !== ordered[i - 1].entryHash) {
      return { valid: false, checked: i, brokenAtId: cur.id };
    }
    const canonical = JSON.stringify({
      prevHash: cur.prevHash,
      id: cur.id,
      adminId: cur.adminId,
      adminUsername: cur.adminUsername,
      action: cur.action,
      targetType: cur.targetType,
      targetId: cur.targetId,
      reason: cur.reason,
      ipAddress: cur.ipAddress,
      createdAt: cur.createdAt,
      metadataJson: cur.metadataJson ?? {},
    });
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(canonical));
    const computedHex = Array.from(new Uint8Array(digest))
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');
    if (computedHex !== cur.entryHash) {
      return { valid: false, checked: i, brokenAtId: cur.id };
    }
  }
  return { valid: true, checked: ordered.length, brokenAtId: null };
}

/**
 * Formats duration in seconds as `HH:MM:SS` for real-time live timers.
 */
export function formatDurationHms(seconds) {
  const safe = Math.max(0, Math.floor(Number(seconds) || 0));
  const h = Math.floor(safe / 3600);
  const m = Math.floor((safe % 3600) / 60);
  const s = safe % 60;
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

/**
 * Formats duration in seconds as concise Vietnamese `Xh Yp` (or `Yp` / `<1p` / `0p`).
 */
export function formatDurationHoursMin(seconds) {
  const safe = Math.max(0, Math.floor(Number(seconds) || 0));
  if (safe === 0) return '0p';
  const h = Math.floor(safe / 3600);
  const m = Math.floor((safe % 3600) / 60);
  if (h > 0) {
    return `${h}h ${String(m).padStart(2, '0')}p`;
  }
  if (m === 0) return '<1p';
  return `${m}p`;
}

/**
 * Validates image/screenshot URLs strictly: allows only safe `https://` (no embedded credentials or traversal)
 * or safe relative `/uploads/...` paths (rejecting `..`, backslashes, and percent-encoded path traversal).
 */
export function sanitizeSafeUrl(raw) {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed || /[\u0000-\u001f\u007f\\]/.test(trimmed)) return null;
  if (trimmed.startsWith('/uploads/') && !trimmed.startsWith('//')) {
    if (!/^\/uploads\/[a-zA-Z0-9._/-]+$/.test(trimmed)) return null;
    if (trimmed.includes('..') || trimmed.includes('//') || /%(?:2e|2f|5c|00)/i.test(trimmed)) {
      return null;
    }
    try {
      const decoded = decodeURIComponent(trimmed);
      if (decoded.includes('..') || decoded.includes('\\') || decoded.includes('\0') || !decoded.startsWith('/uploads/')) {
        return null;
      }
    } catch {
      return null;
    }
    return trimmed;
  }
  if (/(?:^|\/)\.\.(?:\/|$)|%(?:2e|5c|00)/i.test(trimmed)) return null;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== 'https:') return null;
    if (parsed.username || parsed.password || !parsed.hostname) return null;
    if (parsed.pathname.includes('..') || /%(?:2e|5c|00)/i.test(parsed.pathname)) return null;
    return parsed.href;
  } catch {
    return null;
  }
}

/**
 * Neutralizes CSV formula-injection payloads (OWASP CWE-1236) and applies RFC 4180 quoting.
 */
function csvEscapeCell(value) {
  if (value === null || value === undefined) return '';
  if (typeof value === 'number') {
    return Number.isFinite(value) ? String(value) : '';
  }
  let text = String(value);
  if (/^[\t\r\n ]*[=+\-@]|^[\t\r]/.test(text)) {
    text = `'${text}`;
  }
  if (/[",\r\n]/.test(text)) {
    return `"${text.replace(/"/g, '""')}"`;
  }
  return text;
}

/**
 * Formats exact Vietnamese relative last-active duration since logout / inactivity.
 * Pure, zero-DOM helper reused across Admin Portal tables, drawer, and tests.
 */
export function formatExactActivityAgo(lastSeenAtMs, opts = {}) {
  if (opts && opts.isOnline) {
    const plats = Array.isArray(opts.platforms) ? opts.platforms.filter((p) => p && p !== 'unknown') : [];
    const labelMap = { web: 'Web App', android: 'Android', ios: 'iOS', desktop: 'Desktop' };
    if (plats.length > 0) {
      const names = plats.map((p) => labelMap[p] || p).join(' · ');
      return `Đang hoạt động (${names})`;
    }
    return 'Đang hoạt động';
  }
  const ts = Number(lastSeenAtMs);
  if (!Number.isFinite(ts) || ts <= 0) return 'Chưa có dữ liệu hoạt động';
  const now = Number.isFinite(Number(opts?.nowMs)) ? Number(opts.nowMs) : Date.now();
  const diffSec = Math.max(0, Math.floor((now - ts) / 1000));
  if (diffSec < 60) return 'Hoạt động vừa xong';
  const mins = Math.floor(diffSec / 60);
  if (mins < 60) return `Hoạt động ${mins} phút trước`;
  const hours = Math.floor(mins / 60);
  const remMins = mins % 60;
  if (hours < 24) {
    return remMins > 0 ? `Hoạt động ${hours} giờ ${remMins} phút trước` : `Hoạt động ${hours} giờ trước`;
  }
  const days = Math.floor(hours / 24);
  const remHours = hours % 24;
  if (days < 7) {
    return remHours > 0 ? `Hoạt động ${days} ngày ${remHours} giờ trước` : `Hoạt động ${days} ngày trước`;
  }
  return `Hoạt động ${days} ngày trước`;
}

/**
 * Generates an Excel-friendly UTF-8 BOM CSV for the Live Hours & Launch PR Payroll report.
 */
export function buildLiveHoursCsv(report) {
  const fromDate = report?.fromDate ?? '';
  const toDate = report?.toDate ?? '';
  const hosts = Array.isArray(report?.hosts) ? report.hosts : [];
  const periodLabel = fromDate && toDate ? `${fromDate} -> ${toDate}` : '';

  const headers = [
    'Kỳ báo cáo',
    'Username',
    'Tên hiển thị',
    'Số điện thoại',
    'Phân loại',
    'Nhãn PR',
    'Trạng thái Live',
    'Số phiên',
    'Live hôm nay (giờ)',
    'Live hôm nay (Xh Yp)',
    'Tổng giờ trong kỳ (giờ)',
    'Tổng giờ trong kỳ (Xh Yp)',
    'Mục tiêu/ngày (giờ)',
    'KPI hôm nay',
    'Peak người nghe',
    'Quà nhận (KC)',
    'Lương/giờ (VNĐ)',
    'Tạm tính thù lao (VNĐ)',
    'Ghi chú PR',
  ];

  const rows = [headers.map(csvEscapeCell).join(',')];
  for (const h of hosts) {
    const todayHours = Number(((Number(h.todayLiveSeconds) || 0) / 3600).toFixed(2));
    const rangeHours = Number(((Number(h.rangeLiveSeconds) || 0) / 3600).toFixed(2));
    const kpiLabel = h.isPrHost && Number(h.targetHoursDaily) > 0
      ? (h.targetMetToday ? 'Đạt KPI' : 'Chưa đạt')
      : '—';

    const line = [
      periodLabel,
      h.username ?? '',
      h.displayName ?? '',
      h.phoneE164 ?? '',
      h.isPrHost ? 'CTV PR' : 'Host thường',
      h.tierLabel ?? '',
      h.isLiveNow ? 'Đang Live' : 'Offline',
      Number(h.sessionsCount) || 0,
      todayHours,
      formatDurationHoursMin(h.todayLiveSeconds),
      rangeHours,
      formatDurationHoursMin(h.rangeLiveSeconds),
      Number(h.targetHoursDaily) || 0,
      kpiLabel,
      Number(h.peakListeners) || 0,
      Number(h.totalGiftDiamonds) || 0,
      Number(h.hourlyRateVnd) || 0,
      Number(h.estimatedPayVnd) || 0,
      h.prNotes ?? '',
    ];
    rows.push(line.map(csvEscapeCell).join(','));
  }

  return `\uFEFF${rows.join('\r\n')}`;
}

/**
 * Sanitizes a browser download filename to safe ASCII/alphanumeric characters.
 */
export function sanitizeDownloadFilename(raw, fallback = 'export.txt') {
  const cleaned = String(raw || '')
    .trim()
    .replace(/[^a-zA-Z0-9._-]/g, '-')
    .replace(/-{2,}/g, '-')
    .replace(/^[.-]+|[.-]+$/g, '')
    .slice(0, 120);
  return cleaned || fallback;
}

/**
 * Formats remaining JWT session TTL in `MM:SS` (or `Xh MMp` when >= 1 hour).
 */
export function formatSessionCountdown(remainingSec) {
  const safe = Math.max(0, Math.floor(Number(remainingSec) || 0));
  const m = Math.floor(safe / 60);
  const s = safe % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

/**
 * Maps a live SOC Security Posture Score (0-100) + alert count into consistent Vietnamese metadata.
 */
export function formatSecurityPostureMeta(score, alertCount = 0) {
  const safeScore = Math.max(0, Math.min(100, Math.round(Number(score) || 0)));
  const alerts = Math.max(0, Math.floor(Number(alertCount) || 0));
  if (alerts > 0 || safeScore < 65) {
    return {
      score: safeScore,
      grade: 'CẢNH BÁO ĐỎ',
      badgeVariant: 'crimson',
      ringClass: 'soc-score-ring soc-score-ring-alert',
    };
  }
  if (safeScore < 90) {
    return {
      score: safeScore,
      grade: 'AN TOÀN CAO (CÓ LỚP CHỜ)',
      badgeVariant: 'amber',
      ringClass: 'soc-score-ring soc-score-ring-warn',
    };
  }
  return {
    score: safeScore,
    grade: 'PHÁO ĐÀI TỐI THƯỢNG',
    badgeVariant: 'emerald',
    ringClass: 'soc-score-ring',
  };
}

/**
 * Masks sensitive PII strings cleanly for privacy-safe display.
 */
export function maskPiiDisplay(value, kind = 'generic') {
  const text = String(value || '').trim();
  if (!text) return '—';
  if (kind === 'email' && text.includes('@')) {
    const [local, domain] = text.split('@');
    const visible = local.length <= 2 ? local.slice(0, 1) : local.slice(0, 2);
    return `${visible}***@${domain}`;
  }
  if (kind === 'phone' || kind === 'bank') {
    if (text.length <= 4) return '****';
    return `${'*'.repeat(Math.min(8, text.length - 4))}${text.slice(-4)}`;
  }
  if (kind === 'ip') {
    const parts = text.split('.');
    if (parts.length === 4) return `${parts[0]}.${parts[1]}.*.*`;
    return `${text.slice(0, 8)}…`;
  }
  return text.length <= 4 ? '****' : `${text.slice(0, 2)}***${text.slice(-2)}`;
}

/**
 * Computes CSP-safe SVG circular progress gauge geometry (`stroke-dasharray` / `stroke-dashoffset`).
 */
export function computeSocGaugeArc(score, radius = 40) {
  const safeScore = Math.max(0, Math.min(100, Math.round(Number(score) || 0)));
  const r = Math.max(1, Number(radius) || 40);
  const circumference = 2 * Math.PI * r;
  const dashOffset = circumference * (1 - safeScore / 100);
  return {
    score: safeScore,
    radius: r,
    circumference: Number(circumference.toFixed(2)),
    dashOffset: Number(dashOffset.toFixed(2)),
  };
}

/**
 * Classifies an audit action name into a filterable executive category.
 */
export function classifyAuditActionGroup(action) {
  const a = String(action || '').toLowerCase();
  if (a.includes('login') || a.includes('logout') || a.includes('session')) return 'auth';
  if (
    a.includes('ip_ban') ||
    a.includes('unban_ip') ||
    a.includes('fortress') ||
    a.includes('lockdown') ||
    a.includes('hijack') ||
    a.includes('panic') ||
    a.includes('redteam') ||
    a.includes('drill') ||
    a.includes('step_up')
  ) {
    return 'security';
  }
  if (a.includes('diamond') || a.includes('cashout') || a.includes('pr_host') || a.includes('vip')) return 'finance';
  return 'moderation';
}

/**
 * Generates an Excel-friendly UTF-8 BOM CSV for the Finance Watchdog Diamond Holders table
 * with strict OWASP CWE-1236 formula-injection neutralization.
 */
export function buildFinanceHoldersCsv(holders) {
  const list = Array.isArray(holders) ? holders : [];
  const headers = [
    'User ID',
    'Username',
    'Tên hiển thị',
    'VIP Tier',
    'Trạng thái',
    'Đang giữ (KC)',
    'Giá trị quy đổi (VNĐ)',
    'Tổng nạp (KC)',
    'Quà & Hoa nhận (KC)',
    'Admin cấp (KC)',
    'Đã chi (KC)',
    'Đã thu hồi (KC)',
    'Lệch sổ cái (KC)',
    'Cảnh báo bất thường',
  ];
  const rows = [headers.map(csvEscapeCell).join(',')];
  for (const h of list) {
    rows.push(
      [
        h.userId ?? '',
        h.username ?? '',
        h.displayName ?? '',
        Number(h.vipTier) || 0,
        h.isBanned ? 'Đang bị khóa' : 'Hoạt động',
        Number(h.diamonds) || 0,
        Number(h.diamondsValueVnd) || 0,
        Number(h.totalTopup) || 0,
        Number(h.totalGiftReceived) || 0,
        Number(h.totalAdminGrant) || 0,
        Number(h.totalSpent) || 0,
        Number(h.totalCashedOut) || 0,
        Number(h.ledgerDrift) || 0,
        h.isAnomaly ? (h.anomalyReason || 'Bất thường') : 'Khớp sổ cái',
      ]
        .map(csvEscapeCell)
        .join(','),
    );
  }
  return `\uFEFF${rows.join('\r\n')}`;
}

/**
 * Generates an Excel-friendly UTF-8 BOM CSV for the Members directory with CWE-1236 neutralization.
 */
export function buildMembersCsv(items) {
  const list = Array.isArray(items) ? items : [];
  const headers = [
    'User ID',
    'Username',
    'Tên hiển thị',
    'Email',
    'SĐT (+84)',
    'OTP NĐ147',
    'KYC 18+',
    'VIP',
    'Kim Cương',
    'Sao DJ',
    'Số phiên Live',
    'Tổng giờ Live',
    'Trạng thái',
    'IP gần nhất',
  ];
  const rows = [headers.map(csvEscapeCell).join(',')];
  for (const u of list) {
    rows.push(
      [
        u.id ?? '',
        u.username ?? '',
        u.displayName ?? '',
        u.email ?? '',
        u.phoneE164 ?? '',
        u.phoneVerified ? 'Đã xác thực' : 'Chưa OTP',
        u.kycStatus ?? 'unverified',
        Number(u.vipTier) || 0,
        u.isUnlimitedDiamonds ? 'Vô hạn' : Number(u.diamonds) || 0,
        Number(u.stars) || 0,
        Number(u.totalRoomsCount) || 0,
        formatDurationHoursMin(u.totalLiveSeconds),
        u.isBanned ? `Bị khóa: ${u.banReason || ''}` : 'Hoạt động',
        u.lastIp ?? '',
      ]
        .map(csvEscapeCell)
        .join(','),
    );
  }
  return `\uFEFF${rows.join('\r\n')}`;
}

const REPORT_REASON_LABELS = {
  spam: 'Spam / Quảng cáo',
  abuse: 'Xúc phạm / Quấy rối',
  nudity: 'Nội dung nhạy cảm',
  violence: 'Bạo lực / Kích động',
  scam: 'Lừa đảo / Gian lận',
  copyright: 'Vi phạm bản quyền',
  other: 'Lý do khác',
};

/**
 * Translates raw backend report reason codes into crisp Vietnamese labels for the SOC queue.
 */
export function formatReportReasonLabel(reason) {
  const key = String(reason || '').trim().toLowerCase();
  return REPORT_REASON_LABELS[key] || String(reason || 'Khác');
}

/**
 * Builds the canonical payload for 1-click report intervention buttons in Tab 4 Reports.
 */
export function buildQuickReportResolutionPayload(report, action) {
  const targetType = String(report?.targetType || 'item');
  const targetLabel = String(report?.targetLabel || report?.targetId || '').trim();
  const suffix = targetLabel ? ` (${targetLabel.slice(0, 80)})` : '';
  switch (action) {
    case 'stop_room':
      return {
        status: 'resolved',
        action: 'stop_room',
        reason: `Dừng phòng Live vi phạm từ hàng đợi báo cáo (1-click)${suffix}`,
      };
    case 'delete_post':
      return {
        status: 'resolved',
        action: 'delete_post',
        reason: `Xóa ${targetType === 'comment' ? 'bình luận' : 'bài viết'} vi phạm từ hàng đợi báo cáo (1-click)${suffix}`,
      };
    case 'warn':
      return {
        status: 'resolved',
        action: 'warn',
        reason: `Gửi cảnh cáo vi phạm từ hàng đợi báo cáo (1-click)${suffix}`,
      };
    case 'ban_user':
      return {
        status: 'resolved',
        action: 'ban_user',
        reason: `Khóa tài khoản vi phạm từ hàng đợi báo cáo (1-click)${suffix}`,
      };
    case 'none':
    default:
      return {
        status: 'dismissed',
        action: 'none',
        reason: `Bỏ qua báo cáo sau khi kiểm duyệt (1-click)${suffix}`,
      };
  }
}

/**
 * Returns context-aware 1-click intervention buttons tailored to the reported targetType.
 */
export function getAvailableReportQuickActions(report) {
  const targetType = String(report?.targetType || 'user');
  const actions = [];
  if (targetType === 'room') {
    actions.push({ action: 'stop_room', label: 'Dừng phòng Live', variantClass: 'btn-danger' });
  } else if (targetType === 'post' || targetType === 'comment') {
    actions.push({
      action: 'delete_post',
      label: targetType === 'comment' ? 'Xóa bình luận' : 'Xóa bài viết',
      variantClass: 'btn-danger',
    });
  }
  actions.push({ action: 'warn', label: 'Cảnh cáo', variantClass: 'btn-amber-outline' });
  actions.push({ action: 'ban_user', label: 'Khóa tài khoản', variantClass: 'btn-danger-outline' });
  if (targetType === 'user') {
    actions.push({ action: 'stop_room', label: 'Dừng phòng Live', variantClass: 'btn-ghost' });
  }
  actions.push({ action: 'none', label: 'Bỏ qua', variantClass: 'btn-ghost' });
  return actions;
}

// ===========================================================================
// BROWSER CONTROLLER (strictly DOM APIs — zero HTML string sinks)
// ===========================================================================

if (typeof document !== 'undefined') {
  const VN_TZ_OFFSET_MS = 7 * 60 * 60 * 1000;
  const DAY_MS = 24 * 60 * 60 * 1000;

  const isDecoupledEdgeHost =
    typeof window !== 'undefined' &&
    window.location &&
    isDecoupledProductionHost(window.location.hostname);

  const defaultApiBase = isDecoupledEdgeHost
    ? PRODUCTION_API_ORIGIN
    : typeof window !== 'undefined' &&
        window.location &&
        (window.location.protocol === 'http:' || window.location.protocol === 'https:')
      ? window.location.origin
      : 'http://localhost:8080';

  // Strictly in-memory session & state (never persisted to browser storage)
  let apiBase = defaultApiBase;
  let adminToken = '';
  let currentAdmin = null;
  let sessionExpiresAtMs = 0;
  let maxSessionExpiresAtMs = 0;
  let sessionExpiryWarned = false;
  let serverClockOffsetMs = 0;

  let activeTab = 'overview';
  let activeInboxSubtab = 'reports';
  let activeModalConfig = null;
  let activeDrawerUserId = null;
  let privacyModeEnabled = false;
  let privacyScreenLocked = false;
  let cmdPaletteSelectedIdx = 0;

  let cachedOverview = null;
  let cachedLiveHours = null;
  let cachedMembers = [];
  let cachedCashouts = [];
  let cachedFinance = null;
  let cachedAuditEntries = [];
  let cachedAuditMeta = { totalCount: 0, windowStartSeqNo: 1, limit: 300 };
  let cachedSocData = null;
  let membersState = { offset: 0, limit: 50, total: 0 };

  let tickTimerId = null;
  let autoRefreshTimerId = null;
  let idleTimerId = null;
  let isRefreshing = false;
  let isRedTeamDrillRunning = false;

  let idleLockMs = 15 * 60 * 1000;

  // ---- Zero-Trust Client Hardening & Self-XSS Shield (zero console.log in production) ----

  function isEditableElement(target) {
    if (!target || typeof target.tagName !== 'string') return false;
    const tag = target.tagName.toUpperCase();
    return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || Boolean(target.isContentEditable);
  }

  document.addEventListener(
    'keydown',
    (ev) => {
      const key = String(ev.key || '').toUpperCase();
      const mod = ev.ctrlKey || ev.metaKey;
      const blocked =
        key === 'F12' ||
        (mod && ev.shiftKey && (key === 'I' || key === 'J' || key === 'C' || key === 'K')) ||
        (mod && key === 'U');
      if (blocked) {
        ev.preventDefault();
        ev.stopPropagation();
      }
    },
    true,
  );

  document.addEventListener(
    'contextmenu',
    (ev) => {
      if (!isEditableElement(ev.target)) {
        ev.preventDefault();
      }
    },
    true,
  );

  function resetIdleAutoLock() {
    if (privacyScreenLocked) return;
    if (idleTimerId) {
      window.clearTimeout(idleTimerId);
      idleTimerId = null;
    }
    if (!adminToken) return;
    const minsLabel = Math.max(1, Math.round(idleLockMs / 60_000));
    idleTimerId = window.setTimeout(() => {
      void serverLogoutAndClear(`Phiên quản trị tự động khóa sau ${minsLabel} phút không thao tác.`);
    }, idleLockMs);
  }

  for (const evtName of ['pointerdown', 'keydown']) {
    document.addEventListener(evtName, resetIdleAutoLock, { passive: true });
  }
  document.addEventListener('scroll', resetIdleAutoLock, { passive: true, capture: true });

  async function serverLogoutAndClear(noticeMsg) {
    const tokenSnapshot = adminToken;
    const baseSnapshot = apiBase;
    clearSessionState();
    let serverRevoked = true;
    if (tokenSnapshot && baseSnapshot) {
      try {
        const res = await fetchWithTimeout(
          `${baseSnapshot}/api/v1/admin-portal/auth/logout`,
          {
            method: 'POST',
            headers: { Authorization: `Bearer ${tokenSnapshot}` },
          },
          PORTAL_LOGOUT_TIMEOUT_MS,
        );
        serverRevoked = res.ok;
      } catch {
        serverRevoked = false;
      }
    }
    if (noticeMsg) {
      const detail = serverRevoked
        ? noticeMsg
        : `${noticeMsg} (Cảnh báo: không liên lạc được máy chủ để thu hồi JTI tức thì — bộ nhớ cục bộ đã xóa sạch).`;
      showToast('Phiên quản trị đã khóa an toàn', detail, 'warn');
    }
  }

  // ---- Pure DOM Builders ----

  function el(tag, opts = {}, ...children) {
    const node = document.createElement(tag);
    if (opts) {
      if (opts.className) node.className = opts.className;
      if (opts.id) node.id = opts.id;
      const has = (v) => v !== null && v !== undefined;
      if (has(opts.text)) node.textContent = String(opts.text);
      if (has(opts.title)) node.title = String(opts.title);
      if (has(opts.type)) node.type = opts.type;
      if (has(opts.name)) node.name = opts.name;
      if (has(opts.value)) node.value = String(opts.value);
      if (has(opts.placeholder)) node.placeholder = opts.placeholder;
      if (has(opts.checked)) node.checked = Boolean(opts.checked);
      if (has(opts.selected)) node.selected = Boolean(opts.selected);
      if (has(opts.disabled)) node.disabled = Boolean(opts.disabled);
      if (has(opts.required)) node.required = Boolean(opts.required);
      if (has(opts.hidden)) node.hidden = Boolean(opts.hidden);
      if (has(opts.colSpan)) node.colSpan = opts.colSpan;
      if (has(opts.rows)) node.rows = opts.rows;
      if (has(opts.min)) node.min = String(opts.min);
      if (has(opts.max)) node.max = String(opts.max);
      if (has(opts.step)) node.step = String(opts.step);
      if (has(opts.maxLength)) node.maxLength = Number(opts.maxLength);
      if (has(opts.inputMode)) node.inputMode = String(opts.inputMode);
      if (has(opts.autocomplete)) node.autocomplete = String(opts.autocomplete);
      if (has(opts.ariaLabel)) node.setAttribute('aria-label', opts.ariaLabel);
      if (opts.dataset) {
        for (const [k, v] of Object.entries(opts.dataset)) {
          if (v !== undefined && v !== null) node.dataset[k] = String(v);
        }
      }
      if (opts.onClick) node.addEventListener('click', opts.onClick);
      if (opts.onChange) node.addEventListener('change', opts.onChange);
      if (opts.onSubmit) node.addEventListener('submit', opts.onSubmit);
    }
    for (const child of children.flat()) {
      if (child === null || child === undefined || child === false) continue;
      if (typeof child === 'string' || typeof child === 'number') {
        node.appendChild(document.createTextNode(String(child)));
      } else {
        node.appendChild(child);
      }
    }
    return node;
  }

  function makeBadge(text, variant = 'muted') {
    const safeVariant = variant === 'rose' ? 'crimson' : variant === 'sky' ? 'cyan' : variant;
    return el('span', { className: `badge badge-${safeVariant}`, text });
  }

  function makeKpiCard(label, value, sub = '', variant = '') {
    const safeVariant = variant === 'rose' ? 'crimson' : variant === 'sky' ? 'cyan' : variant;
    return el(
      'div',
      { className: `kpi-card${safeVariant ? ` kpi-card-${safeVariant}` : ''}` },
      el('div', { className: 'kpi-label', text: label }),
      el('div', { className: `kpi-value${safeVariant ? ` kpi-value-${safeVariant}` : ''}`, text: value }),
      sub ? el('div', { className: 'kpi-sub', text: sub }) : null,
    );
  }

  function makeEmptyRow(colSpan, message) {
    return el('tr', {}, el('td', { colSpan, className: 'empty-cell', text: message }));
  }

  function makeSafeLink(rawUrl, label = 'Xem ảnh đính kèm') {
    const safe = sanitizeSafeUrl(rawUrl);
    if (!safe) return null;
    let resolvedHref = safe;
    if (safe.startsWith('/uploads/')) {
      const trustedBase = validatePortalApiBase(apiBase);
      if (!trustedBase) return null;
      resolvedHref = `${trustedBase}${safe}`;
    }
    const anchor = document.createElement('a');
    anchor.className = 'safe-link';
    anchor.href = resolvedHref;
    anchor.target = '_blank';
    anchor.rel = 'noopener noreferrer';
    anchor.textContent = label;
    return anchor;
  }

  // ---- Formatters (Vietnam UTC+7) ----

  const fmtNum = (n) => Number(n || 0).toLocaleString('vi-VN');
  const fmtVnd = (n) => `${fmtNum(n)} đ`;

  function vnParts(ms) {
    const d = new Date(Number(ms) + VN_TZ_OFFSET_MS);
    return {
      y: d.getUTCFullYear(),
      mo: String(d.getUTCMonth() + 1).padStart(2, '0'),
      da: String(d.getUTCDate()).padStart(2, '0'),
      hh: String(d.getUTCHours()).padStart(2, '0'),
      mm: String(d.getUTCMinutes()).padStart(2, '0'),
      ss: String(d.getUTCSeconds()).padStart(2, '0'),
    };
  }

  function formatVnYmd(ms) {
    const p = vnParts(ms);
    return `${p.y}-${p.mo}-${p.da}`;
  }

  function formatVnDateTime(ms, withSeconds = false) {
    if (!ms || !Number.isFinite(Number(ms))) return '—';
    const p = vnParts(ms);
    return withSeconds
      ? `${p.da}/${p.mo}/${p.y} ${p.hh}:${p.mm}:${p.ss}`
      : `${p.da}/${p.mo}/${p.y} ${p.hh}:${p.mm}`;
  }

  function formatVnTime(ms) {
    if (!ms || !Number.isFinite(Number(ms))) return '—';
    const p = vnParts(ms);
    return `${p.hh}:${p.mm}`;
  }

  function formatVnClock(ms) {
    const p = vnParts(ms);
    return `VN · ${p.hh}:${p.mm}:${p.ss} · ${p.da}/${p.mo}/${p.y}`;
  }

  function nowServerMs() {
    return Date.now() + serverClockOffsetMs;
  }

  function syncServerClock(serverTimeMs) {
    if (typeof serverTimeMs === 'number' && Number.isFinite(serverTimeMs)) {
      serverClockOffsetMs = serverTimeMs - Date.now();
    }
  }

  // ---- Toasts ----

  function showToast(title, body = '', variant = 'ok') {
    const container = document.getElementById('toast-container');
    if (!container) return;
    const toast = el(
      'div',
      { className: `toast toast-${variant}` },
      el('div', { className: 'toast-title', text: title }),
      body ? el('div', { className: 'toast-body', text: body }) : null,
    );
    container.appendChild(toast);
    window.setTimeout(() => {
      toast.remove();
    }, 5000);
  }

  // ---- Permanent IP Ban Lockout Handling ----

  function triggerPermanentLockout(message) {
    clearSessionState();
    const lockoutBanner = document.getElementById('lockout-banner');
    const lockoutDetail = document.getElementById('lockout-detail');
    const submitBtn = document.getElementById('login-submit-btn');
    const errBox = document.getElementById('login-error');
    if (errBox) errBox.hidden = true;
    if (lockoutDetail) {
      lockoutDetail.textContent =
        message ||
        'Địa chỉ IP của bạn đã bị chặn vĩnh viễn khỏi cổng quản trị DNK Radio do vượt ngưỡng nhập sai.';
    }
    if (lockoutBanner) lockoutBanner.hidden = false;
    if (submitBtn) submitBtn.disabled = true;
  }

  function resetAuditVerificationUi() {
    const verdictEl = document.getElementById('chain-verdict');
    const srvCard = document.getElementById('server-chain-verdict-card');
    const srvBadge = document.getElementById('server-chain-badge');
    const srvDetail = document.getElementById('server-chain-detail');
    const cliCard = document.getElementById('client-chain-verdict-card');
    const cliBadge = document.getElementById('client-chain-badge');
    const cliDetail = document.getElementById('client-chain-detail');

    if (verdictEl) {
      verdictEl.textContent =
        'Chưa chạy kiểm định chuỗi băm SHA-256 — bấm nút bên trên để xác minh toàn bảng máy chủ và chuỗi Web Crypto tại trình duyệt.';
      verdictEl.className = 'verdict-banner';
    }
    if (srvCard) srvCard.className = 'audit-verify-card';
    if (srvBadge) {
      srvBadge.textContent = 'Chưa chạy';
      srvBadge.className = 'badge badge-muted';
    }
    if (srvDetail) {
      srvDetail.textContent =
        'Endpoint: GET /api/v1/admin-portal/audit-logs/verify · Quét toàn bộ admin_audit_logs từ GENESIS_AUDIT_HASH.';
    }
    if (cliCard) cliCard.className = 'audit-verify-card';
    if (cliBadge) {
      cliBadge.textContent = 'Chưa chạy';
      cliBadge.className = 'badge badge-muted';
    }
    if (cliDetail) {
      cliDetail.textContent =
        'Tính lại SHA-256 cục bộ bằng crypto.subtle.digest trên toàn bộ bản ghi đang hiển thị.';
    }
  }

  function renderAuditVerificationVerdict(combined) {
    const verdictEl = document.getElementById('chain-verdict');
    const srvCard = document.getElementById('server-chain-verdict-card');
    const srvBadge = document.getElementById('server-chain-badge');
    const srvDetail = document.getElementById('server-chain-detail');
    const cliCard = document.getElementById('client-chain-verdict-card');
    const cliBadge = document.getElementById('client-chain-badge');
    const cliDetail = document.getElementById('client-chain-detail');

    if (verdictEl) {
      verdictEl.textContent = combined.summaryText;
      verdictEl.className = combined.bannerClass;
    }
    if (srvCard) srvCard.className = `audit-verify-card audit-verify-card-${combined.server.state}`;
    if (srvBadge) {
      srvBadge.textContent = combined.server.badgeText;
      srvBadge.className = `badge badge-${combined.server.badgeVariant}`;
    }
    if (srvDetail) srvDetail.textContent = combined.server.detailText;

    if (cliCard) cliCard.className = `audit-verify-card audit-verify-card-${combined.client.state}`;
    if (cliBadge) {
      cliBadge.textContent = combined.client.badgeText;
      cliBadge.className = `badge badge-${combined.client.badgeVariant}`;
    }
    if (cliDetail) cliDetail.textContent = combined.client.detailText;
  }

  function clearSessionState() {
    adminToken = '';
    currentAdmin = null;
    sessionExpiresAtMs = 0;
    maxSessionExpiresAtMs = 0;
    sessionExpiryWarned = false;
    privacyScreenLocked = false;
    cachedOverview = null;
    cachedLiveHours = null;
    cachedMembers = [];
    cachedCashouts = [];
    cachedFinance = null;
    cachedAuditEntries = [];
    cachedAuditMeta = { totalCount: 0, windowStartSeqNo: 1, limit: 300 };
    cachedSocData = null;
    activeDrawerUserId = null;

    if (tickTimerId) {
      window.clearInterval(tickTimerId);
      tickTimerId = null;
    }
    if (autoRefreshTimerId) {
      window.clearInterval(autoRefreshTimerId);
      autoRefreshTimerId = null;
    }
    if (idleTimerId) {
      window.clearTimeout(idleTimerId);
      idleTimerId = null;
    }

    closeMemberDrawer();
    closeSessionsModal();
    closeActionModal();
    closeCommandPalette();
    const lockOverlay = document.getElementById('privacy-lock-overlay');
    if (lockOverlay) lockOverlay.hidden = true;
    const drillBanner = document.getElementById('soc-drill-banner');
    const drillWrap = document.getElementById('soc-drill-table-wrap');
    const drillBody = document.getElementById('soc-drill-tbody');
    const drillBadge = document.getElementById('soc-drill-badge');
    const drillMeta = document.getElementById('soc-drill-meta');
    if (drillBanner) {
      drillBanner.hidden = true;
      drillBanner.textContent = '';
    }
    if (drillWrap) drillWrap.hidden = true;
    if (drillBody) drillBody.replaceChildren();
    if (drillBadge) {
      drillBadge.textContent = 'Sẵn sàng';
      drillBadge.className = 'badge badge-muted';
    }
    if (drillMeta) {
      drillMeta.textContent =
        'Bấm nút để chạy 8 bài diễn tập mật mã & kiểm soát trực tiếp trên runtime thực (không sửa dữ liệu người dùng, tự động ghi dấu kiểm toán SHA-256).';
    }
    isRedTeamDrillRunning = false;
    const lockdownRibbon = document.getElementById('lockdown-active-banner');
    if (lockdownRibbon) lockdownRibbon.hidden = true;
    resetAuditVerificationUi();

    const pwEl = document.getElementById('admin-password');
    const totpEl = document.getElementById('admin-totp');
    if (pwEl) pwEl.value = '';
    if (totpEl) totpEl.value = '';

    const loginPanel = document.getElementById('login-panel');
    const consoleMain = document.getElementById('console-main');
    if (consoleMain) consoleMain.hidden = true;
    if (loginPanel) loginPanel.hidden = false;
  }

  // ---- Authenticated API Client ----

  async function apiFetch(path, opts = {}) {
    const safeBase = validatePortalApiBase(apiBase);
    if (!safeBase) {
      throw new Error('Máy chủ API quản trị không thuộc danh sách tin cậy.');
    }
    const res = await fetchWithTimeout(
      `${safeBase}${path}`,
      {
        ...opts,
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${adminToken}`,
          ...(opts.headers || {}),
        },
      },
      PORTAL_FETCH_TIMEOUT_MS,
    );
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const code = typeof data?.error?.code === 'string' ? data.error.code : '';
      const msg = sanitizeClientErrorMessage(data?.error?.message || code, `Yêu cầu thất bại (HTTP ${res.status})`);
      if (res.status === 403 && code === 'IP_PERMANENTLY_BANNED') {
        triggerPermanentLockout(msg);
      } else if (res.status === 401) {
        clearSessionState();
        const errBox = document.getElementById('login-error');
        if (errBox) {
          errBox.textContent =
            code === 'SESSION_CONTEXT_MISMATCH' || code === 'SESSION_MAX_LIFETIME_REACHED'
              ? msg
              : 'Phiên quản trị đã hết hạn hoặc bị thu hồi — vui lòng đăng nhập lại bằng TOTP 2FA.';
          errBox.hidden = false;
        }
      }
      const err = new Error(msg);
      err.code = code;
      err.status = res.status;
      throw err;
    }
    return data;
  }

  // ---- Reusable Action Modal ----

  function closeActionModal() {
    activeModalConfig = null;
    const backdrop = document.getElementById('action-modal-backdrop');
    const errBox = document.getElementById('action-modal-error');
    if (backdrop) backdrop.hidden = true;
    if (errBox) errBox.hidden = true;
  }

  function openActionModal(config) {
    activeModalConfig = config;
    const backdrop = document.getElementById('action-modal-backdrop');
    const titleEl = document.getElementById('action-modal-title');
    const subEl = document.getElementById('action-modal-subtitle');
    const warnEl = document.getElementById('action-modal-warning');
    const fieldsEl = document.getElementById('action-modal-fields');
    const errBox = document.getElementById('action-modal-error');
    const submitBtn = document.getElementById('action-modal-submit');

    if (titleEl) titleEl.textContent = config.title || 'Xác nhận thao tác';
    if (subEl) subEl.textContent = config.subtitle || '';
    if (warnEl) {
      warnEl.textContent = config.warning || '';
      warnEl.className = config.warningVariant === 'amber' ? 'modal-warning modal-warning-amber' : 'modal-warning';
      warnEl.hidden = !config.warning;
    }
    if (errBox) errBox.hidden = true;
    if (submitBtn) {
      submitBtn.textContent = config.submitLabel || 'Xác nhận';
      submitBtn.className = `btn btn-${config.submitVariant || 'gold'}`;
      submitBtn.disabled = false;
    }

    const controls = new Map();
    const wrappers = [];

    const readCurrentValues = () => {
      const vals = {};
      for (const f of config.fields || []) {
        const ctrl = controls.get(f.name);
        if (!ctrl) continue;
        if (f.type === 'checkbox') vals[f.name] = Boolean(ctrl.checked);
        else if (f.type === 'number') vals[f.name] = ctrl.value === '' ? 0 : Number(ctrl.value);
        else vals[f.name] = ctrl.value;
      }
      return vals;
    };

    const syncVisibility = () => {
      const vals = readCurrentValues();
      for (const item of wrappers) {
        if (typeof item.field.showWhen === 'function') {
          item.wrapper.hidden = !item.field.showWhen(vals);
        }
      }
    };

    const fieldNodes = [];
    for (const f of config.fields || []) {
      let ctrl;
      if (f.type === 'checkbox') {
        ctrl = el('input', {
          type: 'checkbox',
          name: f.name,
          checked: Boolean(f.value),
          disabled: Boolean(f.disabled),
          onChange: syncVisibility,
        });
        const labelNode = el(
          'label',
          { className: 'checkbox-inline' },
          ctrl,
          el('span', { text: f.label }),
        );
        const wrapper = el(
          'div',
          { className: 'field' },
          labelNode,
          f.helpText ? el('span', { className: 'hint', text: f.helpText }) : null,
        );
        controls.set(f.name, ctrl);
        wrappers.push({ field: f, wrapper });
        fieldNodes.push(wrapper);
        continue;
      }

      if (f.type === 'select') {
        ctrl = el(
          'select',
          { name: f.name, onChange: syncVisibility },
          ...(f.options || []).map((opt) => {
            const o = el('option', { value: opt.value, text: opt.label });
            if (String(opt.value) === String(f.value ?? '')) o.selected = true;
            return o;
          }),
        );
      } else if (f.type === 'textarea') {
        ctrl = el('textarea', {
          name: f.name,
          rows: f.rows || 3,
          value: f.value ?? '',
          placeholder: f.placeholder || '',
          required: Boolean(f.required),
        });
      } else {
        ctrl = el('input', {
          className: f.inputClass || '',
          type: f.type || 'text',
          name: f.name,
          value: f.value ?? '',
          placeholder: f.placeholder || '',
          required: Boolean(f.required),
          min: f.min,
          max: f.max,
          step: f.step,
          maxLength: f.maxLength,
          inputMode: f.inputMode,
          autocomplete: f.autocomplete,
        });
        if (f.digitsOnly) {
          ctrl.addEventListener('input', () => {
            const cap = Number(f.maxLength || 6);
            ctrl.value = ctrl.value.replace(/\D/g, '').slice(0, cap);
          });
        }
      }

      const wrapper = el(
        'label',
        { className: 'field' },
        el('span', { className: 'field-label', text: f.label }),
        ctrl,
        f.helpText ? el('span', { className: 'hint', text: f.helpText }) : null,
      );
      controls.set(f.name, ctrl);
      wrappers.push({ field: f, wrapper });
      fieldNodes.push(wrapper);
    }

    if (fieldsEl) fieldsEl.replaceChildren(...fieldNodes);
    syncVisibility();
    activeModalConfig._readValues = readCurrentValues;
    if (backdrop) backdrop.hidden = false;
  }

  document.getElementById('action-modal-close')?.addEventListener('click', closeActionModal);
  document.getElementById('action-modal-cancel')?.addEventListener('click', closeActionModal);
  document.getElementById('action-modal-backdrop')?.addEventListener('click', (ev) => {
    if (ev.target === ev.currentTarget) closeActionModal();
  });

  document.getElementById('action-modal-form')?.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    if (!activeModalConfig) return;
    const errBox = document.getElementById('action-modal-error');
    const submitBtn = document.getElementById('action-modal-submit');
    if (errBox) errBox.hidden = true;

    const values = activeModalConfig._readValues ? activeModalConfig._readValues() : {};
    for (const f of activeModalConfig.fields || []) {
      if (typeof f.showWhen === 'function' && !f.showWhen(values)) continue;
      if (f.required) {
        const v = String(values[f.name] ?? '').trim();
        if (!v) {
          if (errBox) {
            errBox.textContent = `Vui lòng nhập "${f.label}".`;
            errBox.hidden = false;
          }
          return;
        }
        if (f.minLength && v.length < f.minLength) {
          if (errBox) {
            errBox.textContent = `"${f.label}" cần tối thiểu ${f.minLength} ký tự.`;
            errBox.hidden = false;
          }
          return;
        }
      }
    }

    if (typeof activeModalConfig.validate === 'function') {
      const validationErr = activeModalConfig.validate(values);
      if (validationErr) {
        if (errBox) {
          errBox.textContent = validationErr;
          errBox.hidden = false;
        }
        return;
      }
    }

    const prevText = submitBtn ? submitBtn.textContent : '';
    if (submitBtn) {
      submitBtn.disabled = true;
      submitBtn.textContent = 'Đang thực thi...';
    }
    try {
      await activeModalConfig.onSubmit(values);
      closeActionModal();
    } catch (err) {
      if (errBox) {
        errBox.textContent = err.message || 'Thao tác thất bại';
        errBox.hidden = false;
      }
      if (submitBtn) {
        submitBtn.disabled = false;
        submitBtn.textContent = prevText;
      }
    }
  });

  // ---- Sessions History Modal ----

  function closeSessionsModal() {
    const backdrop = document.getElementById('sessions-modal-backdrop');
    if (backdrop) backdrop.hidden = true;
  }

  function openSessionsModal(host) {
    const backdrop = document.getElementById('sessions-modal-backdrop');
    const titleEl = document.getElementById('sessions-modal-title');
    const subEl = document.getElementById('sessions-modal-subtitle');
    const tbody = document.getElementById('sessions-modal-tbody');

    if (titleEl) titleEl.textContent = `Chi tiết phiên Live · ${host.displayName} (@${host.username})`;
    if (subEl) {
      subEl.textContent = `Tổng ${host.sessionsCount} phiên trong kỳ · ${formatDurationHoursMin(host.rangeLiveSeconds)} (${(host.rangeLiveSeconds / 3600).toFixed(2)} giờ) · Hôm nay: ${formatDurationHoursMin(host.todayLiveSeconds)}`;
    }

    const sessions = Array.isArray(host.sessions) ? host.sessions : [];
    if (tbody) {
      if (sessions.length === 0) {
        tbody.replaceChildren(makeEmptyRow(8, 'Host chưa có phiên live nào trong khoảng thời gian đã chọn.'));
      } else {
        tbody.replaceChildren(
          ...sessions.map((s) => {
            const isLive = s.status === 'live';
            const durNode = isLive
              ? el('span', {
                  className: 'live-timer',
                  text: formatDurationHms(s.durationSeconds),
                  dataset: { liveStartedAt: s.startedAt },
                })
              : el('span', { className: 'mono', text: formatDurationHms(s.durationSeconds) });

            return el(
              'tr',
              {},
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: s.title || 'Phòng Live' }),
                  el('span', { className: 'cell-secondary', text: s.topic || '—' }),
                ),
              ),
              el(
                'td',
                {},
                isLive
                  ? el('span', { className: 'badge badge-emerald' }, el('span', { className: 'live-dot' }), 'ĐANG LIVE')
                  : makeBadge('Đã kết thúc', 'muted'),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack mono' },
                  el('span', { text: `Bắt đầu: ${formatVnDateTime(s.startedAt, true)}` }),
                  el('span', {
                    className: 'cell-secondary',
                    text: s.endedAt ? `Kết thúc: ${formatVnDateTime(s.endedAt, true)}` : 'Đang phát sóng',
                  }),
                ),
              ),
              el('td', {}, durNode),
              el('td', { className: 'num', text: formatDurationHoursMin(s.clippedRangeSeconds) }),
              el('td', { className: 'num', text: fmtNum(s.peakListeners) }),
              el('td', { className: 'num cell-highlight', text: `${fmtNum(s.giftDiamondTotal)} 💎` }),
              el('td', { className: 'cell-secondary', text: s.endReason || (isLive ? '—' : 'Host tự kết thúc') }),
            );
          }),
        );
      }
    }

    if (backdrop) backdrop.hidden = false;
  }

  document.getElementById('sessions-modal-close')?.addEventListener('click', closeSessionsModal);
  document.getElementById('sessions-modal-backdrop')?.addEventListener('click', (ev) => {
    if (ev.target === ev.currentTarget) closeSessionsModal();
  });

  // ---- Navigation & Badges ----

  function setNavBadge(id, count) {
    const node = document.getElementById(id);
    if (!node) return;
    const n = Number(count) || 0;
    node.textContent = String(n);
    node.hidden = n <= 0;
  }

  function switchTab(tabName) {
    activeTab = tabName;
    document.querySelectorAll('.nav-tab').forEach((btn) => {
      const match = btn.getAttribute('data-tab') === tabName;
      btn.classList.toggle('active', match);
      btn.setAttribute('aria-selected', match ? 'true' : 'false');
    });
    document.querySelectorAll('.tab-pane').forEach((pane) => {
      const match = pane.id === `tab-${tabName}`;
      pane.hidden = !match;
      pane.classList.toggle('active', match);
    });
    return loadTabData(tabName);
  }

  function switchInboxSubtab(subtab) {
    activeInboxSubtab = subtab;
    document.querySelectorAll('.subtab-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.getAttribute('data-subtab') === subtab);
    });
    const repPane = document.getElementById('subpane-reports');
    const fbPane = document.getElementById('subpane-feedback');
    if (repPane) repPane.hidden = subtab !== 'reports';
    if (fbPane) fbPane.hidden = subtab !== 'feedback';
  }

  // ---- Static Economics & Signature 3D Gifts Tables ----

  function renderStaticEconomicsTables() {
    const econBody = document.getElementById('economics-tbody');
    if (econBody) {
      econBody.replaceChildren(
        ...IAP_UNIT_ECONOMICS_TABLE.map((r) => {
          const e = computeRowEconomics(r.vnd, r.diamonds);
          return el(
            'tr',
            {},
            el('td', { className: 'cell-primary', text: r.pkg }),
            el('td', { className: 'num', text: fmtVnd(r.vnd) }),
            el('td', { className: 'num', text: `${fmtNum(r.diamonds)} 💎` }),
            el('td', { className: 'num', text: fmtVnd(e.djPayout) }),
            el('td', { className: 'num', text: `${fmtVnd(e.net30)} (${e.pct30}%)` }),
            el('td', { className: 'num cell-highlight', text: `${fmtVnd(e.net15)} (${e.pct15}%)` }),
          );
        }),
      );
    }

    const sigBody = document.getElementById('signature-gifts-tbody');
    if (sigBody) {
      sigBody.replaceChildren(
        ...SIGNATURE_3D_GIFTS.map((g) =>
          el(
            'tr',
            {},
            el('td', {}, el('code', { text: g.code })),
            el('td', { className: 'cell-primary', text: g.name }),
            el('td', { className: 'num cell-highlight', text: `${fmtNum(g.diamonds)} 💎` }),
            el('td', { text: g.renderer }),
            el('td', { text: g.vapx }),
            el('td', { className: 'cell-secondary', text: g.budget }),
          ),
        ),
      );
    }
  }

  // =========================================================================
  // TAB 1: OVERVIEW & LIVE MONITOR
  // =========================================================================

  function renderOverviewKpis(o) {
    const grid = document.getElementById('kpi-grid');
    if (!grid) return;

    const makeKpi = ({ label, value, sub, variant = '', onClick = null }) =>
      el(
        'div',
        {
          className: `kpi-card${variant ? ` kpi-card-${variant}` : ''}${onClick ? ' kpi-card-clickable' : ''}`,
          onClick,
        },
        el('div', { className: 'kpi-label', text: label }),
        el('div', { className: `kpi-value${variant ? ` kpi-value-${variant}` : ''}`, text: value }),
        el('div', { className: 'kpi-sub', text: sub }),
      );

    const onlineInfo = formatOnlinePlatformSummary(o);

    grid.replaceChildren(
      makeKpi({
        label: 'Đang đăng nhập & Kết nối',
        value: `${fmtNum(onlineInfo.total)} online`,
        sub: onlineInfo.kpiSub,
        variant: onlineInfo.total > 0 ? 'emerald' : '',
      }),
      makeKpi({
        label: 'Tổng thành viên',
        value: fmtNum(o.totalUsers),
        sub: `+${fmtNum(o.newUsersToday)} hôm nay · +${fmtNum(o.newUsers7d)} (7 ngày) · ${fmtNum(o.verifiedPhoneUsers)} OTP · ${fmtNum(o.bannedUsers)} bị khóa`,
        onClick: () => switchTab('members'),
      }),
      makeKpi({
        label: 'Phòng đang Live & Người nghe',
        value: `${fmtNum(o.liveRooms)} phòng · ${fmtNum(o.onlineListenersNow)} nghe`,
        sub: o.liveRooms > 0 ? 'Đang phát sóng trực tuyến' : 'Chưa có phòng nào đang phát',
        variant: o.liveRooms > 0 ? 'emerald' : '',
      }),
      makeKpi({
        label: 'Tổng giờ Live hôm nay',
        value: formatDurationHoursMin(o.totalLiveSecondsToday),
        sub: `${fmtNum(o.activePrHostsLive)} CTV PR đang lên sóng · Ngày ${o.todayDateVn || ''}`,
        onClick: () => switchTab('live-hours'),
      }),
      makeKpi({
        label: 'Báo cáo vi phạm chờ xử lý',
        value: fmtNum(o.pendingReports),
        sub: 'Hàng đợi kiểm duyệt SLA 24h (NĐ 147)',
        variant: Number(o.pendingReports) > 0 ? 'amber' : '',
        onClick: () => {
          switchInboxSubtab('reports');
          switchTab('inbox');
        },
      }),
      makeKpi({
        label: 'Hộp thư góp ý đang mở',
        value: fmtNum(o.openFeedbackCount),
        sub: 'Thư người dùng đang mở / đang xem xét',
        variant: Number(o.openFeedbackCount) > 0 ? 'amber' : '',
        onClick: () => {
          switchInboxSubtab('feedback');
          switchTab('inbox');
        },
      }),
      makeKpi({
        label: 'Lệnh rút Sao chờ duyệt',
        value: fmtNum(o.pendingCashouts),
        sub: 'KYC 18+ · 1 Sao = 50 VNĐ',
        variant: Number(o.pendingCashouts) > 0 ? 'amber' : '',
        onClick: () => switchTab('cashouts'),
      }),
      makeKpi({
        label: 'IP đang bị chặn vĩnh viễn',
        value: fmtNum(o.activeIpBansCount),
        sub: 'Tường lửa 5 lần sai / 5 phút',
        variant: Number(o.activeIpBansCount) > 0 ? 'crimson' : '',
        onClick: () => switchTab('firewall'),
      }),
      makeKpi({
        label: 'Sổ cái Kim cương & Dòng tiền',
        value: o.ledgerBalanced ? 'HỢP LỆ (SUM=0)' : 'CẢNH BÁO LỆCH',
        sub: `${fmtNum(o.diamondsInCirculation)} 💎 (~${fmtVnd(Number(o.diamondsInCirculation || 0) * 1000)}) · Chờ thu hồi: ${fmtNum(o.pendingDiamondCashouts || 0)} · Quà hôm nay: ${fmtNum(o.giftsTodayDiamonds)} 💎`,
        variant: o.ledgerBalanced ? 'emerald' : 'crimson',
        onClick: () => switchTab('finance'),
      }),
    );

    setNavBadge('badge-live-rooms', o.liveRooms);
    setNavBadge('badge-pr-live', o.activePrHostsLive);
    setNavBadge('badge-inbox-open', Number(o.pendingReports || 0) + Number(o.openFeedbackCount || 0));
    setNavBadge('badge-cashouts-pending', o.pendingCashouts);
    setNavBadge('badge-finance-alerts', Number(o.pendingDiamondCashouts || 0) + (o.ledgerBalanced ? 0 : 1));
    setNavBadge('badge-ip-bans', o.activeIpBansCount);

    const subRep = document.getElementById('subbadge-reports');
    const subFb = document.getElementById('subbadge-feedback');
    if (subRep) subRep.textContent = String(o.pendingReports ?? 0);
    if (subFb) subFb.textContent = String(o.openFeedbackCount ?? 0);
    const pendingPill = document.getElementById('reports-pending-pill');
    if (pendingPill) {
      const pendingCount = Number(o.pendingReports || 0);
      pendingPill.textContent = `Chờ xử lý: ${pendingCount}`;
      pendingPill.className = `badge ${pendingCount > 0 ? 'badge-crimson' : 'badge-emerald'}`;
    }

    if (o.emergencyLockdown) {
      syncLockdownBanner(o.emergencyLockdown);
    }
    const cachedSocAlertCount = Number(cachedSocData?.posture?.alertCount || 0);
    const lockdownActiveFlag =
      o.emergencyLockdown &&
      (o.emergencyLockdown.freezeDiamondGrants ||
        o.emergencyLockdown.freezeCashouts ||
        o.emergencyLockdown.freezeLegacyAdminWrites)
        ? 1
        : 0;
    const socAlerts = Math.max(
      cachedSocAlertCount + lockdownActiveFlag,
      (o.ledgerBalanced ? 0 : 1) + lockdownActiveFlag,
    );
    setNavBadge('badge-soc-alerts', socAlerts);
  }

  function syncLockdownBanner(lockdown) {
    const ribbon = document.getElementById('lockdown-active-banner');
    const textEl = document.getElementById('lockdown-banner-text');
    if (!ribbon || !textEl) return;
    const flags = [];
    if (lockdown?.freezeDiamondGrants) flags.push('ĐÓNG BĂNG CẤP KIM CƯƠNG');
    if (lockdown?.freezeCashouts) flags.push('ĐÓNG BĂNG DUYỆT CHI RÚT TIỀN');
    if (lockdown?.freezeLegacyAdminWrites) flags.push('KHÓA API QUẢN TRỊ PHỤ');
    if (flags.length === 0) {
      ribbon.hidden = true;
      return;
    }
    textEl.textContent = `🚨 DEFCON ĐANG BẬT: ${flags.join(' · ')}${lockdown?.updatedBy ? ` (Bởi @${lockdown.updatedBy})` : ''}`;
    ribbon.hidden = false;
  }

  function openForceStopRoomModal(room) {
    openActionModal({
      title: 'Dừng phòng Live khẩn cấp',
      subtitle: `${room.title} · Host: ${room.djDisplayName} (@${room.djUsername})`,
      warning: 'Hành động này lập tức ngắt phòng phát sóng của Host, giải phóng ghế mic và ghi nhận vào sổ cái kiểm toán bất biến SHA-256.',
      submitLabel: 'Dừng phòng ngay',
      submitVariant: 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do dừng phòng bắt buộc (kiểm toán NĐ 147)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Vi phạm nội dung phát sóng theo báo cáo #...',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/rooms/${encodeURIComponent(room.id)}/force-stop`, {
          method: 'POST',
          body: JSON.stringify({ reason: values.reason.trim() }),
        });
        showToast('Đã dừng phòng Live khẩn cấp', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), loadLiveMonitor(), loadGlobalBroadcasts()]);
      },
    });
  }

  function renderLiveMonitor(data) {
    const active = Array.isArray(data?.activeRooms) ? data.activeRooms : [];
    const ended = Array.isArray(data?.endedTodayRooms) ? data.endedTodayRooms : [];

    const countPill = document.getElementById('live-rooms-count-pill');
    if (countPill) countPill.textContent = `${active.length} phòng đang phát`;

    const activeBody = document.getElementById('live-rooms-tbody');
    if (activeBody) {
      if (active.length === 0) {
        activeBody.replaceChildren(makeEmptyRow(7, 'Hiện chưa có phòng Live nào đang phát sóng.'));
      } else {
        activeBody.replaceChildren(
          ...active.map((r) =>
            el(
              'tr',
              {},
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('button', {
                    type: 'button',
                    className: 'btn-link',
                    text: r.djDisplayName,
                    onClick: () => openMemberDrawer(r.djId),
                  }),
                  el('span', { className: 'cell-secondary mono', text: `@${r.djUsername}` }),
                  r.isPrHost
                    ? el(
                        'div',
                        { className: 'badge-row' },
                        makeBadge(r.prTierLabel || 'CTV PR', 'gold'),
                      )
                    : null,
                ),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: r.title }),
                  el('div', { className: 'badge-row' }, makeBadge(r.topic || 'Radio', 'cyan')),
                ),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el(
                    'span',
                    { className: 'badge badge-emerald' },
                    el('span', { className: 'live-dot' }),
                    el('span', {
                      className: 'live-timer',
                      text: formatDurationHms(r.elapsedSeconds),
                      dataset: { liveStartedAt: r.startedAt },
                    }),
                  ),
                  el('span', { className: 'cell-secondary', text: `Lên sóng: ${formatVnTime(r.startedAt)}` }),
                ),
              ),
              el(
                'td',
                { className: 'num' },
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: `${fmtNum(r.listenersNow)} đang nghe` }),
                  el('span', { className: 'cell-secondary', text: `Peak: ${fmtNum(r.peakListeners)}` }),
                ),
              ),
              el('td', { className: 'num', text: `${fmtNum(r.occupiedSeats)} ghế` }),
              el(
                'td',
                { className: 'num' },
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-highlight', text: `${fmtNum(r.giftDiamondTotal)} 💎` }),
                  el('span', { className: 'cell-secondary', text: `♥ ${fmtNum(r.likeTotal)}` }),
                ),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'action-group' },
                  el('button', {
                    type: 'button',
                    className: 'btn btn-ghost btn-xs',
                    text: 'Hồ sơ',
                    onClick: () => openMemberDrawer(r.djId),
                  }),
                  el('button', {
                    type: 'button',
                    className: 'btn btn-danger btn-xs',
                    text: 'Dừng phòng khẩn cấp',
                    onClick: () => openForceStopRoomModal(r),
                  }),
                ),
              ),
            ),
          ),
        );
      }
    }

    const endedBody = document.getElementById('ended-rooms-tbody');
    if (endedBody) {
      if (ended.length === 0) {
        endedBody.replaceChildren(makeEmptyRow(7, 'Chưa có phiên Live nào kết thúc trong ngày hôm nay.'));
      } else {
        endedBody.replaceChildren(
          ...ended.map((r) =>
            el(
              'tr',
              {},
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('button', {
                    type: 'button',
                    className: 'btn-link',
                    text: r.djDisplayName,
                    onClick: () => openMemberDrawer(r.djId),
                  }),
                  el('span', { className: 'cell-secondary mono', text: `@${r.djUsername}` }),
                  r.isPrHost ? el('div', { className: 'badge-row' }, makeBadge('CTV PR', 'gold')) : null,
                ),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: r.title }),
                  el('span', { className: 'cell-secondary', text: r.topic || '—' }),
                ),
              ),
              el('td', { className: 'mono', text: `${formatVnTime(r.startedAt)} → ${formatVnTime(r.endedAt)}` }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'mono cell-primary', text: formatDurationHms(r.durationSeconds) }),
                  el('span', { className: 'cell-secondary', text: formatDurationHoursMin(r.durationSeconds) }),
                ),
              ),
              el('td', { className: 'num', text: fmtNum(r.peakListeners) }),
              el('td', { className: 'num cell-highlight', text: `${fmtNum(r.giftDiamondTotal)} 💎` }),
              el('td', { className: 'cell-secondary', text: r.endReason || 'Host tự kết thúc' }),
            ),
          ),
        );
      }
    }
  }

  function renderOnlineConnections(data) {
    const info = formatOnlinePlatformSummary(data);
    const totalPill = document.getElementById('online-total-pill');
    const webPill = document.getElementById('online-web-pill');
    const mobilePill = document.getElementById('online-mobile-pill');
    if (totalPill) totalPill.textContent = info.totalPill;
    if (webPill) webPill.textContent = info.webPill;
    if (mobilePill) mobilePill.textContent = info.mobilePill;

    const tbody = document.getElementById('online-users-tbody');
    if (!tbody) return;
    const users = Array.isArray(data?.users) ? data.users : [];
    if (users.length === 0) {
      tbody.replaceChildren(makeEmptyRow(5, 'Hiện chưa có người dùng nào đang đăng nhập / kết nối.'));
      return;
    }

    const platformBadge = (p) => {
      if (p === 'web') return makeBadge('🌐 Web App', 'cyan');
      if (p === 'android') return makeBadge('📱 Android App', 'emerald');
      if (p === 'ios') return makeBadge('📱 iOS App', 'gold');
      if (p === 'desktop') return makeBadge('💻 Desktop', 'muted');
      return makeBadge('Ứng dụng', 'muted');
    };

    tbody.replaceChildren(
      ...users.map((u) => {
        const plats = Array.isArray(u.platforms) && u.platforms.length > 0 ? u.platforms : [u.primaryPlatform || 'unknown'];
        return el(
          'tr',
          {},
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('button', {
                type: 'button',
                className: 'btn-link',
                text: u.displayName || u.username || u.userId,
                onClick: () => openMemberDrawer(u.userId),
              }),
              el(
                'div',
                { className: 'badge-row' },
                el('span', { className: 'cell-secondary mono', text: `@${u.username || ''}` }),
                Number(u.vipTier || 0) > 0 ? makeBadge(`VIP ${u.vipTier}`, 'gold') : null,
              ),
            ),
          ),
          el('td', {}, el('div', { className: 'badge-row' }, ...plats.map((p) => platformBadge(p)))),
          el(
            'td',
            { className: 'mono' },
            el(
              'div',
              { className: 'cell-stack' },
              u.viaSocket
                ? makeBadge(`${fmtNum(u.socketCount || 1)} socket online`, 'emerald')
                : makeBadge('Phiên HTTP hoạt động', 'amber'),
              el('span', { className: 'cell-secondary mono pii-value', text: u.ip ? `IP: ${u.ip}` : 'IP: —' }),
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('span', {
                className: 'cell-primary',
                text: formatExactActivityAgo(u.lastActivityAt, { nowMs: nowServerMs() }),
              }),
              el('span', { className: 'mono cell-secondary', text: formatVnDateTime(u.lastActivityAt, true) }),
            ),
          ),
          el(
            'td',
            {},
            el('button', {
              type: 'button',
              className: 'btn btn-ghost btn-xs',
              text: 'Xem hồ sơ',
              onClick: () => openMemberDrawer(u.userId),
            }),
          ),
        );
      }),
    );
  }

  async function loadOnlineConnections() {
    const data = await apiFetch('/api/v1/admin-portal/online-connections');
    syncServerClock(data.serverTimeMs);
    renderOnlineConnections(data);
  }

  async function loadOverview() {
    const data = await apiFetch('/api/v1/admin-portal/overview');
    syncServerClock(data.serverTimeMs);
    cachedOverview = data;
    renderOverviewKpis(data);
  }

  async function loadLiveMonitor() {
    const data = await apiFetch('/api/v1/admin-portal/live-monitor');
    syncServerClock(data.serverTimeMs);
    renderLiveMonitor(data);
  }

  function renderGlobalBroadcastHistory(data) {
    const tbody = document.getElementById('global-broadcast-history-tbody');
    if (!tbody) return;
    const recent = Array.isArray(data?.recent) ? data.recent : [];
    if (recent.length === 0) {
      tbody.replaceChildren(makeEmptyRow(5, 'Chưa có thông báo toàn phòng live nào gần đây.'));
      return;
    }
    tbody.replaceChildren(
      ...recent.slice(0, 12).map((b) =>
        el(
          'tr',
          {},
          el('td', { className: 'mono cell-secondary', text: formatVnDateTime(b.createdAt) }),
          el(
            'td',
            {},
            b.kind === 'vip_gift'
              ? makeBadge('Quà VIP Độc Quyền', 'gold')
              : makeBadge('Admin Thông Báo', 'crimson'),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-primary', text: b.senderName || 'Admin' }),
              b.roomTitle
                ? el('span', { className: 'cell-secondary', text: `Phòng: ${b.roomTitle}` })
                : null,
            ),
          ),
          el('td', { className: 'cell-primary', text: b.message || '—' }),
          el(
            'td',
            { className: 'mono num' },
            el('span', { text: `${Math.round((Number(b.durationMs) || 15000) / 1000)}s` }),
            b.isActive ? makeBadge('Đang hiện', 'emerald') : null,
          ),
        ),
      ),
    );
  }

  async function loadGlobalBroadcasts() {
    try {
      const data = await apiFetch('/api/v1/admin-portal/broadcasts/global');
      renderGlobalBroadcastHistory(data);
    } catch (err) {
      if (err?.status === 401 || err?.code === 'IP_PERMANENTLY_BANNED') throw err;
      renderGlobalBroadcastHistory({ recent: [] });
    }
  }

  // =========================================================================
  // TAB 2: LIVE HOURS ATTENDANCE & LAUNCH PR HOST PAYROLL
  // =========================================================================

  function applyLiveHoursPreset(preset) {
    const now = nowServerMs();
    const toStr = formatVnYmd(now);
    let fromStr = toStr;
    if (preset === '7d') fromStr = formatVnYmd(now - 6 * DAY_MS);
    if (preset === '30d') fromStr = formatVnYmd(now - 29 * DAY_MS);

    const fromInput = document.getElementById('lh-from');
    const toInput = document.getElementById('lh-to');
    if (fromInput) fromInput.value = fromStr;
    if (toInput) toInput.value = toStr;

    document.querySelectorAll('.preset-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.getAttribute('data-preset') === preset);
    });
  }

  function openPrHostModal(host) {
    openActionModal({
      title: `Thiết lập CTV PR Khai Trương · ${host.displayName}`,
      subtitle: `@${host.username} · ID: ${host.userId}`,
      submitLabel: 'Lưu cấu hình CTV PR',
      submitVariant: 'gold',
      fields: [
        {
          name: 'isActive',
          label: 'Kích hoạt tư cách CTV PR Khai Trương',
          type: 'checkbox',
          value: true,
          helpText: host.isPrHost
            ? 'Host này hiện đang là CTV PR. Bỏ tích và lưu để hủy tư cách CTV PR.'
            : 'Tích chọn để ghi nhận thành viên này là CTV PR Khai Trương và bắt đầu tính KPI/thù lao.',
        },
        {
          name: 'tierLabel',
          label: 'Nhãn nhóm / Hạng CTV PR',
          type: 'text',
          value: host.tierLabel || 'CTV PR Khai Trương',
          placeholder: 'Ví dụ: PR Ca Tối · Tier A',
        },
        {
          name: 'hourlyRateVnd',
          label: 'Đơn giá thù lao / giờ (VNĐ)',
          type: 'number',
          min: 0,
          max: 50000000,
          step: 5000,
          value: Number(host.hourlyRateVnd || 0),
        },
        {
          name: 'targetHoursDaily',
          label: 'Mục tiêu số giờ Live / ngày (KPI)',
          type: 'number',
          min: 0,
          max: 24,
          step: 0.5,
          value: Number(host.targetHoursDaily || 2),
        },
        {
          name: 'notes',
          label: 'Ghi chú nội bộ về lịch trực / thanh toán',
          type: 'textarea',
          rows: 2,
          value: host.prNotes || '',
          placeholder: 'Ví dụ: Ca 20h-22h, chuyển khoản Chủ Nhật hằng tuần',
        },
        {
          name: 'reason',
          label: 'Lý do kiểm toán (bắt buộc)',
          type: 'text',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Duyệt gói CTV PR khai trương tháng này',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/pr-hosts/${encodeURIComponent(host.userId)}`, {
          method: 'PUT',
          body: JSON.stringify({
            isActive: Boolean(values.isActive),
            tierLabel: String(values.tierLabel || '').trim(),
            hourlyRateVnd: Number(values.hourlyRateVnd || 0),
            targetHoursDaily: Number(values.targetHoursDaily || 0),
            notes: String(values.notes || '').trim(),
            reason: String(values.reason || '').trim(),
          }),
        });
        showToast('Đã cập nhật cấu hình CTV PR', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), loadLiveHours()]);
        if (activeDrawerUserId === host.userId) {
          await openMemberDrawer(host.userId);
        }
      },
    });
  }

  function renderLiveHours(report) {
    cachedLiveHours = report;
    const fetchedAtMs = Date.now();
    const s = report?.summary || {};
    const hosts = Array.isArray(report?.hosts) ? report.hosts : [];

    const rangeLabel = document.getElementById('lh-range-label');
    if (rangeLabel) {
      rangeLabel.textContent = `Kỳ báo cáo: ${report.fromDate} → ${report.toDate} (Hôm nay VN: ${report.todayDate}) · Hiển thị ${hosts.length} host`;
    }

    const summaryGrid = document.getElementById('lh-summary-grid');
    if (summaryGrid) {
      summaryGrid.replaceChildren(
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Tổng Host lên sóng' }),
          el('div', { className: 'kpi-value', text: `${fmtNum(s.totalHosts)} host` }),
          el('div', { className: 'kpi-sub', text: `${fmtNum(s.totalSessions)} phiên trong kỳ lọc` }),
        ),
        el(
          'div',
          { className: `kpi-card${Number(s.liveNowCount) > 0 ? ' kpi-card-emerald' : ''}` },
          el('div', { className: 'kpi-label', text: 'Đang Live ngay lúc này' }),
          el('div', {
            className: `kpi-value${Number(s.liveNowCount) > 0 ? ' kpi-value-emerald' : ''}`,
            text: `${fmtNum(s.liveNowCount)} phòng`,
          }),
          el('div', { className: 'kpi-sub', text: 'Đếm thời gian trực tiếp từng giây' }),
        ),
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Tổng giờ Live trong kỳ' }),
          el('div', { className: 'kpi-value', text: formatDurationHoursMin(s.totalRangeSeconds) }),
          el('div', {
            className: 'kpi-sub',
            text: `${((Number(s.totalRangeSeconds) || 0) / 3600).toFixed(2)} giờ · Hôm nay: ${formatDurationHoursMin(s.totalTodaySeconds)}`,
          }),
        ),
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Tổng tạm tính thù lao PR' }),
          el('div', { className: 'kpi-value', text: fmtVnd(s.totalEstimatedPayVnd) }),
          el('div', { className: 'kpi-sub', text: `${fmtNum(s.prHostsTargetMetToday)} CTV PR đạt KPI hôm nay` }),
        ),
      );
    }

    const tbody = document.getElementById('lh-tbody');
    if (!tbody) return;
    if (hosts.length === 0) {
      tbody.replaceChildren(makeEmptyRow(8, 'Không có Host hoặc CTV PR nào phù hợp bộ lọc trong khoảng thời gian này.'));
      return;
    }

    tbody.replaceChildren(
      ...hosts.map((h) => {
        const activeSession = Array.isArray(h.sessions) ? h.sessions.find((x) => x.status === 'live') : null;
        const statusCellContent = h.isLiveNow
          ? el(
              'div',
              { className: 'cell-stack' },
              el(
                'span',
                { className: 'badge badge-emerald' },
                el('span', { className: 'live-dot' }),
                'ĐANG LIVE · ',
                el('span', {
                  className: 'live-timer',
                  text: formatDurationHms(h.currentSessionSeconds),
                  dataset: activeSession?.startedAt
                    ? { liveStartedAt: activeSession.startedAt }
                    : { liveBaseSec: h.currentSessionSeconds, liveFetchedAt: fetchedAtMs },
                }),
              ),
              el('span', {
                className: 'cell-secondary',
                text: `${h.currentRoomTitle || 'Phòng Live'} · ${fmtNum(h.currentListeners)} nghe`,
              }),
            )
          : makeBadge('Offline', 'muted');

        const kpiNodes = [el('span', { className: 'cell-primary num', text: formatDurationHoursMin(h.todayLiveSeconds) })];
        if (h.isPrHost && Number(h.targetHoursDaily) > 0) {
          const targetSec = Number(h.targetHoursDaily) * 3600;
          const pct = Math.min(100, Math.round((Number(h.todayLiveSeconds || 0) / targetSec) * 100));
          kpiNodes.push(
            el('progress', { className: 'kpi-progress', max: 100, value: pct }),
            makeBadge(
              h.targetMetToday
                ? `Đạt KPI (${h.targetHoursDaily}h)`
                : `${pct}% / ${h.targetHoursDaily}h`,
              h.targetMetToday ? 'emerald' : 'amber',
            ),
          );
        }

        const payCell = Number(h.hourlyRateVnd) > 0
          ? el(
              'div',
              { className: 'cell-stack num' },
              el('span', { className: 'cell-secondary', text: `${fmtVnd(h.hourlyRateVnd)}/giờ` }),
              el('span', { className: 'cell-highlight', text: fmtVnd(h.estimatedPayVnd) }),
            )
          : el('span', { className: 'cell-secondary', text: '—' });

        return el(
          'tr',
          {},
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('button', {
                type: 'button',
                className: 'btn-link',
                text: h.displayName,
                onClick: () => openMemberDrawer(h.userId),
              }),
              el('span', { className: 'cell-secondary mono', text: `@${h.username}` }),
              h.phoneE164 ? el('span', { className: 'cell-secondary mono pii-value', text: h.phoneE164 }) : null,
              h.isPrHost
                ? el(
                    'div',
                    { className: 'badge-row' },
                    makeBadge('CTV PR', 'gold'),
                    h.tierLabel ? makeBadge(h.tierLabel, 'cyan') : null,
                  )
                : null,
              h.prNotes ? el('span', { className: 'cell-secondary', text: h.prNotes }) : null,
            ),
          ),
          el('td', {}, statusCellContent),
          el('td', { className: 'num cell-primary', text: fmtNum(h.sessionsCount) }),
          el('td', {}, el('div', { className: 'cell-stack' }, ...kpiNodes)),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack num' },
              el('span', { className: 'cell-primary', text: formatDurationHoursMin(h.rangeLiveSeconds) }),
              el('span', { className: 'cell-secondary', text: `${((Number(h.rangeLiveSeconds) || 0) / 3600).toFixed(2)} giờ` }),
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack num' },
              el('span', { text: `Peak ${fmtNum(h.peakListeners)}` }),
              el('span', { className: 'cell-highlight', text: `${fmtNum(h.totalGiftDiamonds)} 💎` }),
            ),
          ),
          el('td', {}, payCell),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'action-group' },
              el('button', {
                type: 'button',
                className: 'btn btn-ghost btn-xs',
                text: 'Xem phiên',
                onClick: () => openSessionsModal(h),
              }),
              el('button', {
                type: 'button',
                className: 'btn btn-gold btn-xs',
                text: 'Thiết lập CTV PR',
                onClick: () => openPrHostModal(h),
              }),
            ),
          ),
        );
      }),
    );
  }

  async function loadLiveHours() {
    const fromVal = document.getElementById('lh-from')?.value || '';
    const toVal = document.getElementById('lh-to')?.value || '';
    const qVal = document.getElementById('lh-search')?.value.trim() || '';
    const prOnly = Boolean(document.getElementById('lh-pr-only')?.checked);

    const qs = new URLSearchParams();
    if (fromVal) qs.set('from', fromVal);
    if (toVal) qs.set('to', toVal);
    if (qVal) qs.set('q', qVal);
    if (prOnly) qs.set('prOnly', 'true');

    const report = await apiFetch(`/api/v1/admin-portal/live-hours?${qs.toString()}`);
    syncServerClock(report.serverTimeMs);
    renderLiveHours(report);
  }

  function exportLiveHoursCsv() {
    if (!cachedLiveHours) {
      showToast('Chưa có dữ liệu chấm công', 'Vui lòng tải báo cáo trước khi xuất CSV.', 'error');
      return;
    }
    const csvText = buildLiveHoursCsv(cachedLiveHours);
    const blob = new Blob([csvText], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = sanitizeDownloadFilename(
      `cham-cong-live-${cachedLiveHours.fromDate || 'report'}_den_${cachedLiveHours.toDate || 'today'}.csv`,
      'cham-cong-live.csv',
    );
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    showToast('Đã xuất tệp CSV Excel (UTF-8 BOM)', a.download);
  }

  function exportMembersCsv() {
    if (!Array.isArray(cachedMembers) || cachedMembers.length === 0) {
      showToast('Chưa có danh sách thành viên', 'Vui lòng tải trang thành viên trước khi xuất CSV.', 'warn');
      return;
    }
    const csvText = buildMembersCsv(cachedMembers);
    const blob = new Blob([csvText], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = sanitizeDownloadFilename(`thanh-vien-dnk-${formatVnYmd(nowServerMs())}.csv`, 'thanh-vien.csv');
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    showToast('Đã xuất CSV danh sách thành viên', a.download);
  }

  function exportFinanceHoldersCsv() {
    const holders = cachedFinance?.holders || [];
    if (holders.length === 0) {
      showToast('Chưa có dữ liệu đối soát dòng tiền', 'Vui lòng tải tab Dòng Tiền trước khi xuất CSV.', 'warn');
      return;
    }
    const csvText = buildFinanceHoldersCsv(holders);
    const blob = new Blob([csvText], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = sanitizeDownloadFilename(`doi-soat-kim-cuong-${formatVnYmd(nowServerMs())}.csv`, 'doi-soat-kim-cuong.csv');
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    showToast('Đã xuất CSV Đối Soát Kim Cương (UTF-8 BOM)', a.download);
  }

  // =========================================================================
  // TAB 3: MEMBERS DIRECTORY & SLIDE-OVER DEEP INSPECTOR DRAWER
  // =========================================================================

  function renderMembers(data) {
    const items = Array.isArray(data?.items) ? data.items : [];
    cachedMembers = items;
    membersState.total = Number(data?.total ?? 0);

    const totalLabel = document.getElementById('members-total-label');
    const pageInfo = document.getElementById('members-page-info');
    const prevBtn = document.getElementById('members-prev-btn');
    const nextBtn = document.getElementById('members-next-btn');

    const currentPage = Math.floor(membersState.offset / membersState.limit) + 1;
    const totalPages = Math.max(1, Math.ceil(membersState.total / membersState.limit));
    if (totalLabel) totalLabel.textContent = `Tổng ${fmtNum(membersState.total)} thành viên phù hợp · Hiển thị ${items.length}`;
    if (pageInfo) pageInfo.textContent = `Trang ${currentPage} / ${totalPages}`;
    if (prevBtn) prevBtn.disabled = membersState.offset <= 0;
    if (nextBtn) nextBtn.disabled = membersState.offset + membersState.limit >= membersState.total;

    const tbody = document.getElementById('members-tbody');
    if (!tbody) return;
    if (items.length === 0) {
      tbody.replaceChildren(makeEmptyRow(8, 'Không tìm thấy thành viên nào khớp tiêu chí.'));
      return;
    }

    tbody.replaceChildren(
      ...items.map((u) => {
        const nameRow = el(
          'div',
          { className: 'title-with-pill' },
          u.isLiveNow ? el('span', { className: 'live-dot', title: 'Đang phát Live' }) : null,
          el('button', {
            type: 'button',
            className: 'btn-link',
            text: u.displayName || u.username,
            onClick: () => openMemberDrawer(u.id),
          }),
        );

        const roleBadges = el(
          'div',
          { className: 'badge-row' },
          u.role && u.role !== 'user' ? makeBadge(u.role, 'cyan') : null,
          u.isPrHost ? makeBadge(u.prTierLabel || 'CTV PR', 'gold') : null,
          Number(u.vipTier) > 0 ? makeBadge(`VIP ${u.vipTier}`, 'gold') : null,
          u.isVfxTestAccount ? makeBadge('Test VFX (0 xu)', 'cyan') : null,
          u.e2eeEnabled ? makeBadge('E2EE 🔒', 'emerald') : null,
          makeBadge(`Lv.${u.level || 1}`, 'muted'),
        );

        const kycMeta = formatKycStatusMeta(u.kycStatus);
        const complianceBadges = el(
          'div',
          { className: 'badge-row' },
          u.phoneVerified ? makeBadge('OTP +84 ✓', 'emerald') : makeBadge('Chưa OTP', 'amber'),
          u.kycStatus && u.kycStatus !== 'unverified' ? makeBadge(kycMeta.label, kycMeta.variant) : null,
          u.isMinorUnder16
            ? makeBadge(u.guardianVerified ? '<16 · Giám hộ ✓' : '<16 · Thiếu giám hộ', u.guardianVerified ? 'cyan' : 'crimson')
            : null,
        );

        return el(
          'tr',
          {},
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              nameRow,
              el('span', { className: 'cell-secondary mono', text: `@${u.username}` }),
              roleBadges,
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el(
                'div',
                { className: 'title-with-pill' },
                el('span', { className: 'cell-primary mono pii-value', text: u.email || 'Chưa có email' }),
                u.email
                  ? el('button', {
                      type: 'button',
                      className: 'btn btn-ghost btn-xs',
                      text: 'Copy',
                      title: 'Sao chép email đăng ký',
                      onClick: () => {
                        navigator.clipboard?.writeText(u.email).then(
                          () => showToast('Đã sao chép email', maskPiiDisplay(u.email, 'email')),
                          () => showToast('Không thể sao chép vào clipboard', 'Trình duyệt từ chối quyền clipboard.', 'warn'),
                        );
                      },
                    })
                  : null,
              ),
              el('span', { className: 'mono cell-secondary pii-value', text: u.phoneE164 || 'Chưa liên kết SĐT' }),
              complianceBadges,
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('span', {
                className: 'mono cell-primary',
                text: formatVnDateTime(u.createdAt),
                title: formatVnDateTime(u.createdAt, true),
              }),
              el('span', { className: 'cell-secondary', text: `Nguồn: ${u.provider || '—'}` }),
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              u.isOnline
                ? makeBadge(
                    formatExactActivityAgo(u.lastSeenAt, { isOnline: true, platforms: u.onlinePlatforms }),
                    'emerald',
                  )
                : el('span', {
                    className: 'cell-primary',
                    text: formatExactActivityAgo(u.lastSeenAt, { nowMs: nowServerMs() }),
                    title: formatVnDateTime(u.lastSeenAt, true),
                  }),
              el('span', {
                className: 'mono cell-secondary',
                text: u.lastLogoutAt
                  ? `Cuối: ${formatVnDateTime(u.lastSeenAt)} · Đăng xuất: ${formatVnDateTime(u.lastLogoutAt)}`
                  : formatVnDateTime(u.lastSeenAt),
              }),
              el('span', {
                className: 'cell-secondary mono pii-value',
                text: `${u.lastIp || 'Chưa có IP'} · ${fmtNum(u.devicesCount)} thiết bị`,
              }),
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack num' },
              el('span', {
                className: 'cell-highlight',
                text: `${u.isUnlimitedDiamonds ? '∞ Vô hạn' : fmtNum(u.diamonds)} 💎`,
              }),
              el('span', { className: 'cell-secondary', text: `${fmtNum(u.stars)} ⭐` }),
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack num' },
              el('span', { className: 'cell-primary', text: `${fmtNum(u.totalRoomsCount)} phiên` }),
              el('span', { className: 'cell-secondary', text: formatDurationHoursMin(u.totalLiveSeconds) }),
            ),
          ),
          el(
            'td',
            {},
            u.isBanned
              ? el(
                  'div',
                  { className: 'cell-stack' },
                  makeBadge('Đang bị khóa', 'crimson'),
                  u.banReason ? el('span', { className: 'cell-secondary', text: u.banReason }) : null,
                )
              : makeBadge('Hoạt động', 'emerald'),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'action-group' },
              el('button', {
                type: 'button',
                className: 'btn btn-gold btn-xs',
                text: 'Chi tiết',
                onClick: () => openMemberDrawer(u.id),
              }),
              el('button', {
                type: 'button',
                className: 'btn btn-ghost btn-xs',
                text: '💎 Kim cương',
                onClick: () => openGrantDiamondsModal(u),
              }),
            ),
          ),
        );
      }),
    );
  }

  async function loadMembers(resetOffset = false) {
    if (resetOffset) membersState.offset = 0;
    const q = document.getElementById('members-search')?.value.trim() || '';
    const filter = document.getElementById('members-filter')?.value || 'all';
    const sort = document.getElementById('members-sort')?.value || 'newest';

    const qs = new URLSearchParams({
      filter,
      sort,
      limit: String(membersState.limit),
      offset: String(membersState.offset),
    });
    if (q) qs.set('q', q);

    const data = await apiFetch(`/api/v1/admin-portal/members?${qs.toString()}`);
    if (data?.serverTimeMs) syncServerClock(data.serverTimeMs);
    renderMembers(data);
  }

  function closeMemberDrawer() {
    activeDrawerUserId = null;
    const backdrop = document.getElementById('member-drawer-backdrop');
    const drawer = document.getElementById('member-drawer');
    if (backdrop) backdrop.hidden = true;
    if (drawer) drawer.hidden = true;
  }

  function makeInfoItem(label, value, isMono = false, isPii = false) {
    return el(
      'div',
      { className: 'info-item' },
      el('span', { className: 'info-item-label', text: label }),
      el('span', { className: `info-item-value${isMono ? ' mono' : ''}${isPii ? ' pii-value' : ''}`, text: value ?? '—' }),
    );
  }

  function openGrantDiamondsModal(member) {
    const memberId = member.id || member.userId;
    const balanceText = member.isUnlimitedDiamonds ? '∞ Vô hạn' : `${fmtNum(member.diamonds)} 💎`;
    openActionModal({
      title: 'Cấp / Thu Hồi Kim Cương (Sổ cái kép)',
      subtitle: `${member.displayName || member.username} (@${member.username}) · Số dư hiện tại: ${balanceText}`,
      warningVariant: 'amber',
      warning: `🛡 Cầu chì bảo vệ kinh tế (Financial Circuit Breaker): Tối đa ${fmtNum(ADMIN_MAX_SINGLE_DIAMOND_GRANT)} 💎 / mỗi lần cấp phát · Tổng hạn mức toàn hệ thống ${fmtNum(ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL)} 💎 / 24 giờ. Nhập số âm (tối đa -${fmtNum(ADMIN_MAX_SINGLE_DIAMOND_DEDUCT)} 💎) để thu hồi Kim Cương.`,
      submitLabel: 'Thực thi giao dịch Kim Cương',
      submitVariant: 'gold',
      fields: [
        {
          name: 'amount',
          label: 'Số Kim Cương cấp (+) hoặc thu hồi (-)',
          type: 'number',
          required: true,
          min: -ADMIN_MAX_SINGLE_DIAMOND_DEDUCT,
          max: ADMIN_MAX_SINGLE_DIAMOND_GRANT,
          step: 1,
          placeholder: 'Ví dụ: 5000 hoặc -200',
          helpText: `Cấp phát: +1 đến +${fmtNum(ADMIN_MAX_SINGLE_DIAMOND_GRANT)} 💎/lần (tổng 24h ≤ ${fmtNum(ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL)} 💎) · Thu hồi: -1 đến -${fmtNum(ADMIN_MAX_SINGLE_DIAMOND_DEDUCT)} 💎.`,
        },
        {
          name: 'reason',
          label: 'Lý do kiểm toán bắt buộc (ghi nối chuỗi SHA-256)',
          type: 'textarea',
          rows: 3,
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Bù đơn nạp MB Bank mã FT26340... hoặc Thu hồi Kim Cương lỗi hệ thống',
        },
      ],
      validate: (values) => {
        const check = validateDiamondGrantAmount(values.amount);
        return check.ok ? null : check.error;
      },
      onSubmit: async (values) => {
        const check = validateDiamondGrantAmount(values.amount);
        if (!check.ok) throw new Error(check.error);
        const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(memberId)}/diamonds`, {
          method: 'POST',
          body: JSON.stringify({ amount: check.amount, reason: String(values.reason || '').trim() }),
        });
        showToast(
          'Đã cập nhật số dư Kim cương',
          `Số dư mới: ${fmtNum(res.balance)} 💎 · Hash ${String(res.auditHash).slice(0, 12)}…`,
        );
        await Promise.all([
          activeDrawerUserId === memberId ? openMemberDrawer(memberId) : Promise.resolve(),
          loadOverview(),
          activeTab === 'members' ? loadMembers() : Promise.resolve(),
          activeTab === 'finance' ? loadFinanceWatchdog() : Promise.resolve(),
        ]);
      },
    });
  }

  function buildDrawerQuickForms(member, prHost) {
    // 0. Staff KYC 18+ Review (POST /api/v1/admin-portal/members/:id/kyc/review)
    const kycMeta = formatKycStatusMeta(member.kycStatus);
    const kycReasonInput = el('input', {
      type: 'text',
      placeholder: 'Lý do phê duyệt / từ chối KYC 18+ (bắt buộc >= 3 ký tự)',
      required: true,
    });
    const kycApproveBtn = el('button', {
      type: 'button',
      className: 'btn btn-emerald btn-sm',
      text: member.kycStatus === 'verified' ? 'Đã duyệt KYC 18+' : '✓ Phê duyệt KYC 18+',
      disabled: member.kycStatus === 'verified',
    });
    const kycRejectBtn = el('button', {
      type: 'button',
      className: 'btn btn-danger-outline btn-sm',
      text: '✕ Từ chối KYC',
    });

    const submitKycReview = async (decision) => {
      const checked = buildKycReviewPayload(decision, kycReasonInput.value);
      if (!checked.ok) {
        showToast('Thiếu thông tin xét duyệt KYC', checked.error, 'error');
        return;
      }
      kycApproveBtn.disabled = true;
      kycRejectBtn.disabled = true;
      try {
        const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/kyc/review`, {
          method: 'POST',
          body: JSON.stringify(checked.payload),
        });
        const approved = res.kycStatus === 'verified';
        showToast(
          approved ? 'Đã phê duyệt hồ sơ KYC 18+' : 'Đã từ chối hồ sơ KYC 18+',
          `Trạng thái: ${res.kycStatus} · Audit Hash ${String(res.auditHash || '').slice(0, 12)}…`,
        );
        await Promise.all([
          openMemberDrawer(member.id),
          loadOverview(),
          activeTab === 'members' ? loadMembers() : Promise.resolve(),
          activeTab === 'cashouts' ? loadCashouts() : Promise.resolve(),
        ]);
      } catch (err) {
        showToast('Lỗi xét duyệt KYC 18+', err.message, 'error');
        kycApproveBtn.disabled = member.kycStatus === 'verified';
        kycRejectBtn.disabled = false;
      }
    };

    kycApproveBtn.addEventListener('click', () => void submitKycReview('verified'));
    kycRejectBtn.addEventListener('click', () => void submitKycReview('rejected'));

    const kycForm = el(
      'form',
      {
        className: `drawer-form-card${member.kycStatus === 'pending' ? ' kyc-review-card-pending' : ''}`,
        onSubmit: (ev) => {
          ev.preventDefault();
          if (member.kycStatus !== 'verified') {
            void submitKycReview('verified');
          }
        },
      },
      el(
        'div',
        { className: 'drawer-form-head' },
        el('h4', { text: 'Xét Duyệt Hồ Sơ KYC 18+ (Staff Review)' }),
        makeBadge(kycMeta.fullLabel, kycMeta.variant),
      ),
      el(
        'div',
        { className: 'kyc-review-meta' },
        el(
          'span',
          {},
          'Họ tên KYC: ',
          el('span', { className: member.kycFullName ? 'pii-value' : '', text: member.kycFullName || 'Chưa nộp hồ sơ' }),
        ),
        el('span', { text: `· 18+: ${member.age18Verified ? 'Đã xác nhận ✓' : 'Chưa xác nhận'}` }),
        member.kycVerifiedAt ? el('span', { className: 'mono', text: `· Duyệt: ${formatVnDateTime(member.kycVerifiedAt)}` }) : null,
      ),
      kycReasonInput,
      el('div', { className: 'action-group' }, kycApproveBtn, kycRejectBtn),
    );

    // 1. Grant / Deduct Diamonds (with Financial Circuit Breaker guardrails)
    const diamAmountInput = el('input', {
      type: 'number',
      step: 1,
      min: -ADMIN_MAX_SINGLE_DIAMOND_DEDUCT,
      max: ADMIN_MAX_SINGLE_DIAMOND_GRANT,
      placeholder: '+5000 hoặc -200 (Tối đa +500.000)',
      required: true,
    });
    const diamReasonInput = el('input', {
      type: 'text',
      placeholder: 'Lý do cấp / trừ Kim cương (bắt buộc >= 3 ký tự)',
      required: true,
    });
    const diamBtn = el('button', { type: 'submit', className: 'btn btn-gold btn-sm', text: 'Cập nhật Kim Cương' });
    const diamModalBtn = el('button', {
      type: 'button',
      className: 'btn btn-ghost btn-xs',
      text: 'Mở hộp thoại chi tiết',
      onClick: () => openGrantDiamondsModal(member),
    });
    const diamForm = el(
      'form',
      {
        className: 'drawer-form-card',
        onSubmit: async (ev) => {
          ev.preventDefault();
          const check = validateDiamondGrantAmount(diamAmountInput.value);
          const reason = diamReasonInput.value.trim();
          if (!check.ok) {
            showToast('Số Kim cương vượt hạn mức / không hợp lệ', check.error, 'error');
            return;
          }
          if (reason.length < 3) {
            showToast('Thiếu lý do kiểm toán', 'Lý do tối thiểu 3 ký tự.', 'error');
            return;
          }
          diamBtn.disabled = true;
          try {
            const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/diamonds`, {
              method: 'POST',
              body: JSON.stringify({ amount: check.amount, reason }),
            });
            showToast('Đã cập nhật số dư Kim cương', `Số dư mới: ${fmtNum(res.balance)} 💎 · Hash ${String(res.auditHash).slice(0, 12)}…`);
            await Promise.all([
              openMemberDrawer(member.id),
              loadOverview(),
              activeTab === 'members' ? loadMembers() : Promise.resolve(),
              activeTab === 'finance' ? loadFinanceWatchdog() : Promise.resolve(),
            ]);
          } catch (err) {
            showToast('Lỗi cập nhật Kim cương', err.message, 'error');
            diamBtn.disabled = false;
          }
        },
      },
      el('div', { className: 'drawer-form-head' }, el('h4', { text: 'Cấp / Trừ Kim Cương (Sổ cái kép)' }), diamModalBtn),
      el(
        'div',
        { className: 'circuit-breaker-note' },
        el('span', { text: '🛡' }),
        el(
          'span',
          {},
          el('strong', { text: 'Cầu chì bảo vệ kinh tế: ' }),
          `Tối đa ${fmtNum(ADMIN_MAX_SINGLE_DIAMOND_GRANT)} 💎 / lần cấp · Giới hạn ${fmtNum(ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL)} 💎 / 24h toàn hệ thống.`,
        ),
      ),
      el('div', { className: 'drawer-form-row' }, diamAmountInput, diamReasonInput),
      el('div', { className: 'action-group' }, diamBtn),
    );

    // 2. PR Host Config
    const prActiveCb = el('input', { type: 'checkbox', checked: Boolean(prHost?.isActive) });
    const prTierInput = el('input', {
      type: 'text',
      value: prHost?.tierLabel || 'CTV PR Khai Trương',
      placeholder: 'Nhãn CTV PR',
    });
    const prRateInput = el('input', {
      type: 'number',
      min: 0,
      max: 50000000,
      step: 5000,
      value: Number(prHost?.hourlyRateVnd || 0),
      placeholder: 'Lương/giờ (VNĐ)',
    });
    const prTargetInput = el('input', {
      type: 'number',
      min: 0,
      max: 24,
      step: 0.5,
      value: Number(prHost?.targetHoursDaily ?? 2),
      placeholder: 'Mục tiêu giờ/ngày',
    });
    const prNotesInput = el('input', {
      type: 'text',
      value: prHost?.notes || '',
      placeholder: 'Ghi chú lịch trực / ca live',
    });
    const prReasonInput = el('input', {
      type: 'text',
      placeholder: 'Lý do kiểm toán (bắt buộc >= 3 ký tự)',
      required: true,
    });
    const prBtn = el('button', { type: 'submit', className: 'btn btn-gold btn-sm', text: 'Lưu cấu hình CTV PR' });
    const prForm = el(
      'form',
      {
        className: 'drawer-form-card',
        onSubmit: async (ev) => {
          ev.preventDefault();
          const reason = prReasonInput.value.trim();
          if (reason.length < 3) {
            showToast('Thiếu lý do kiểm toán', 'Lý do tối thiểu 3 ký tự.', 'error');
            return;
          }
          prBtn.disabled = true;
          try {
            const res = await apiFetch(`/api/v1/admin-portal/pr-hosts/${encodeURIComponent(member.id)}`, {
              method: 'PUT',
              body: JSON.stringify({
                isActive: prActiveCb.checked,
                tierLabel: prTierInput.value.trim(),
                hourlyRateVnd: Number(prRateInput.value || 0),
                targetHoursDaily: Number(prTargetInput.value || 0),
                notes: prNotesInput.value.trim(),
                reason,
              }),
            });
            showToast('Đã lưu cấu hình CTV PR', `Hash ${String(res.auditHash).slice(0, 12)}…`);
            await Promise.all([
              openMemberDrawer(member.id),
              loadOverview(),
              activeTab === 'live-hours' ? loadLiveHours() : Promise.resolve(),
              activeTab === 'members' ? loadMembers() : Promise.resolve(),
            ]);
          } catch (err) {
            showToast('Lỗi thiết lập CTV PR', err.message, 'error');
            prBtn.disabled = false;
          }
        },
      },
      el('h4', { text: 'Thiết lập CTV PR / Lương Giờ Live' }),
      el('label', { className: 'checkbox-inline' }, prActiveCb, el('span', { text: 'Kích hoạt CTV PR Khai Trương' })),
      el(
        'div',
        { className: 'drawer-form-row' },
        el('label', { className: 'field' }, el('span', { className: 'field-label', text: 'Nhãn PR' }), prTierInput),
        el('label', { className: 'field' }, el('span', { className: 'field-label', text: 'Lương/giờ (VNĐ)' }), prRateInput),
      ),
      el(
        'div',
        { className: 'drawer-form-row' },
        el('label', { className: 'field' }, el('span', { className: 'field-label', text: 'Mục tiêu giờ/ngày' }), prTargetInput),
        el('label', { className: 'field' }, el('span', { className: 'field-label', text: 'Ghi chú' }), prNotesInput),
      ),
      prReasonInput,
      el('div', { className: 'action-group' }, prBtn),
    );

    // 3. Ban / Unban Member
    let banForm;
    if (member.isBanned) {
      const unbanReasonInput = el('input', {
        type: 'text',
        placeholder: 'Lý do mở khóa tài khoản (bắt buộc >= 3 ký tự)',
        required: true,
      });
      const unbanBtn = el('button', { type: 'submit', className: 'btn btn-emerald btn-sm', text: 'Mở khóa tài khoản' });
      banForm = el(
        'form',
        {
          className: 'drawer-form-card',
          onSubmit: async (ev) => {
            ev.preventDefault();
            const reason = unbanReasonInput.value.trim();
            if (reason.length < 3) {
              showToast('Thiếu lý do kiểm toán', 'Lý do tối thiểu 3 ký tự.', 'error');
              return;
            }
            unbanBtn.disabled = true;
            try {
              const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/unban`, {
                method: 'POST',
                body: JSON.stringify({ reason }),
              });
              showToast('Đã mở khóa tài khoản', `Hash ${String(res.auditHash).slice(0, 12)}…`);
              await Promise.all([openMemberDrawer(member.id), loadOverview(), activeTab === 'members' ? loadMembers() : Promise.resolve()]);
            } catch (err) {
              showToast('Lỗi mở khóa tài khoản', err.message, 'error');
              unbanBtn.disabled = false;
            }
          },
        },
        el('h4', { text: 'Tài khoản đang bị khóa' }),
        el('p', {
          className: 'hint',
          text: `Lý do khóa: ${member.banReason || '—'}${member.banExpiresAt ? ` · Hết hạn: ${formatVnDateTime(member.banExpiresAt)}` : ' · Khóa vĩnh viễn'}`,
        }),
        unbanReasonInput,
        el('div', { className: 'action-group' }, unbanBtn),
      );
    } else {
      const modeSelect = el(
        'select',
        {},
        el('option', { value: 'permanent', text: 'Khóa vĩnh viễn' }),
        el('option', { value: 'temporary', text: 'Tạm khóa theo số ngày' }),
      );
      const daysInput = el('input', { type: 'number', min: 1, max: 3650, value: 7, placeholder: 'Số ngày' });
      const daysWrap = el('label', { className: 'field', hidden: true }, el('span', { className: 'field-label', text: 'Số ngày khóa' }), daysInput);
      modeSelect.addEventListener('change', () => {
        daysWrap.hidden = modeSelect.value !== 'temporary';
      });
      const banReasonInput = el('input', {
        type: 'text',
        placeholder: 'Lý do khóa tài khoản (bắt buộc >= 3 ký tự)',
        required: true,
      });
      const banBtn = el('button', { type: 'submit', className: 'btn btn-danger btn-sm', text: 'Khóa tài khoản' });
      banForm = el(
        'form',
        {
          className: 'drawer-form-card',
          onSubmit: async (ev) => {
            ev.preventDefault();
            const reason = banReasonInput.value.trim();
            if (reason.length < 3) {
              showToast('Thiếu lý do kiểm toán', 'Lý do tối thiểu 3 ký tự.', 'error');
              return;
            }
            const permanent = modeSelect.value === 'permanent';
            const days = permanent ? undefined : Math.max(1, Math.min(3650, Math.round(Number(daysInput.value || 7))));
            banBtn.disabled = true;
            try {
              const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/ban`, {
                method: 'POST',
                body: JSON.stringify({ reason, permanent, ...(days ? { days } : {}) }),
              });
              showToast('Đã khóa tài khoản thành viên', `Hash ${String(res.auditHash).slice(0, 12)}…`);
              await Promise.all([openMemberDrawer(member.id), loadOverview(), activeTab === 'members' ? loadMembers() : Promise.resolve()]);
            } catch (err) {
              showToast('Lỗi khóa tài khoản', err.message, 'error');
              banBtn.disabled = false;
            }
          },
        },
        el('h4', { text: 'Khóa Tài Khoản Thành Viên' }),
        el(
          'div',
          { className: 'drawer-form-row' },
          el('label', { className: 'field' }, el('span', { className: 'field-label', text: 'Thời hạn' }), modeSelect),
          daysWrap,
        ),
        banReasonInput,
        el('div', { className: 'action-group' }, banBtn),
      );
    }

    // 1B. Set VIP Tier (0 - 10)
    const vipSelect = el(
      'select',
      {},
      ...Array.from({ length: 11 }, (_, tier) =>
        el('option', {
          value: String(tier),
          text: tier === 0 ? 'VIP 0 (Thường)' : `VIP ${tier}${tier === 10 ? ' · Chí Tôn Hoàng Đế' : ''}`,
          selected: Number(member.vipTier ?? 0) === tier,
        }),
      ),
    );
    const vipReasonInput = el('input', {
      type: 'text',
      placeholder: 'Lý do thay đổi hạng VIP (bắt buộc >= 3 ký tự)',
      required: true,
    });
    const vipBtn = el('button', { type: 'submit', className: 'btn btn-gold btn-sm', text: 'Cập nhật Hạng VIP' });
    const vipForm = el(
      'form',
      {
        className: 'drawer-form-card',
        onSubmit: async (ev) => {
          ev.preventDefault();
          const reason = vipReasonInput.value.trim();
          if (reason.length < 3) {
            showToast('Thiếu lý do kiểm toán', 'Lý do tối thiểu 3 ký tự.', 'error');
            return;
          }
          vipBtn.disabled = true;
          try {
            const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/vip`, {
              method: 'POST',
              body: JSON.stringify({ vipTier: Number(vipSelect.value), reason }),
            });
            showToast(`Đã cập nhật VIP ${res.vipTier}`, `Hash ${String(res.auditHash).slice(0, 12)}…`);
            await Promise.all([openMemberDrawer(member.id), activeTab === 'members' ? loadMembers() : Promise.resolve()]);
          } catch (err) {
            showToast('Lỗi cập nhật VIP', err.message, 'error');
            vipBtn.disabled = false;
          }
        },
      },
      el('h4', { text: 'Bật / Chỉnh Hạng VIP (0 – 10)' }),
      el('div', { className: 'drawer-form-row' }, vipSelect, vipReasonInput),
      el('div', { className: 'action-group' }, vipBtn),
    );

    // 4. Force Logout & Sever All Active Sockets (Incident Response)
    const forceLogoutCard = el(
      'div',
      { className: 'drawer-form-card' },
      el('h4', { text: 'Đuổi Khỏi Mọi Thiết Bị (Thu Hồi Token + Ngắt Socket)' }),
      el('p', {
        className: 'hint',
        text: 'Thu hồi ngay toàn bộ refresh token đang sống và ngắt kết nối WebSocket thời gian thực của tài khoản mà không khóa nick.',
      }),
      el(
        'div',
        { className: 'action-group' },
        el('button', {
          type: 'button',
          className: 'btn btn-danger-outline btn-sm',
          text: '⚡ Đá đăng xuất toàn bộ thiết bị',
          onClick: () => openForceLogoutMemberModal(member),
        }),
      ),
    );

    const orderedForms =
      member.kycStatus === 'pending'
        ? [kycForm, diamForm, vipForm, prForm, forceLogoutCard, banForm]
        : [diamForm, kycForm, vipForm, prForm, forceLogoutCard, banForm];
    return el('div', { className: 'drawer-actions-grid' }, ...orderedForms);
  }

  function openForceLogoutMemberModal(member) {
    openActionModal({
      title: `Đá đăng xuất toàn thiết bị · @${member.username}`,
      subtitle: `${member.displayName || member.username} · ID: ${member.id}`,
      warningVariant: 'amber',
      warning:
        'Thu hồi toàn bộ refresh token và ngắt ngay các kết nối Socket.IO hiện tại của thành viên này. Hành động được ghi chuỗi SHA-256.',
      submitLabel: 'Thực thi Đá đăng xuất',
      submitVariant: 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do kiểm toán bắt buộc (>= 3 ký tự)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Nghi ngờ tài khoản bị đăng nhập trái phép, buộc đăng nhập lại',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(member.id)}/force-logout`, {
          method: 'POST',
          body: JSON.stringify({ reason: String(values.reason || '').trim() }),
        });
        showToast(
          `Đã thu hồi phiên @${member.username}`,
          `${fmtNum(res.revokedTokens)} token thu hồi · ${fmtNum(res.disconnectedSockets)} socket đã ngắt · Hash ${String(res.auditHash).slice(0, 12)}…`,
        );
        await Promise.all([
          activeDrawerUserId === member.id ? openMemberDrawer(member.id) : Promise.resolve(),
          loadOverview(),
          activeTab === 'overview' ? loadOnlineConnections() : Promise.resolve(),
        ]);
      },
    });
  }

  function renderDrawerTable(headers, rows, emptyMsg) {
    return el(
      'div',
      { className: 'table-wrap' },
      el(
        'table',
        { className: 'data-table' },
        el('thead', {}, el('tr', {}, ...headers.map((h) => el('th', { text: h })))),
        el('tbody', {}, ...(rows.length > 0 ? rows : [makeEmptyRow(headers.length, emptyMsg)])),
      ),
    );
  }

  async function openMemberDrawer(userId) {
    activeDrawerUserId = userId;
    const backdrop = document.getElementById('member-drawer-backdrop');
    const drawer = document.getElementById('member-drawer');
    const titleEl = document.getElementById('drawer-title');
    const subEl = document.getElementById('drawer-subtitle');
    const badgesEl = document.getElementById('drawer-badges');
    const bodyEl = document.getElementById('drawer-body');

    if (backdrop) backdrop.hidden = false;
    if (drawer) drawer.hidden = false;
    if (titleEl) titleEl.textContent = 'Đang tải hồ sơ thành viên...';
    if (subEl) subEl.textContent = userId;
    if (badgesEl) badgesEl.replaceChildren();
    if (bodyEl) bodyEl.replaceChildren(el('p', { className: 'hint', text: 'Đang truy xuất dữ liệu từ máy chủ...' }));

    try {
      const detail = await apiFetch(`/api/v1/admin-portal/members/${encodeURIComponent(userId)}`);
      if (activeDrawerUserId !== userId) return;

      if (detail?.serverTimeMs) syncServerClock(detail.serverTimeMs);
      const m = detail.member;
      const pr = detail.prHost;
      const rooms = Array.isArray(detail.rooms) ? detail.rooms : [];
      const txns = Array.isArray(detail.transactions) ? detail.transactions : [];
      const devices = Array.isArray(detail.devices) ? detail.devices : [];
      const sessions = Array.isArray(detail.recentSessions) ? detail.recentSessions : [];
      const loginAudits = Array.isArray(detail.recentLoginAudits) ? detail.recentLoginAudits : [];
      const reportsAgainst = Array.isArray(detail.reportsAgainst) ? detail.reportsAgainst : [];
      const reportsBy = Array.isArray(detail.reportsBy) ? detail.reportsBy : [];
      const feedbacks = Array.isArray(detail.feedbacks) ? detail.feedbacks : [];

      if (titleEl) titleEl.textContent = `${m.displayName || m.username}`;
      if (subEl) subEl.textContent = `@${m.username} · ID: ${m.id}`;
      if (badgesEl) {
        const drawerKycMeta = formatKycStatusMeta(m.kycStatus);
        const badgeNodes = [
          m.isOnline ? makeBadge('● ĐANG ONLINE', 'emerald') : makeBadge(formatExactActivityAgo(m.lastSeenAt, { nowMs: nowServerMs() }), 'muted'),
          m.isBanned ? makeBadge('ĐANG BỊ KHÓA', 'crimson') : makeBadge('Hoạt động', 'emerald'),
          pr?.isActive ? makeBadge(`CTV PR · ${pr.tierLabel}`, 'gold') : null,
          m.phoneVerifiedAt ? makeBadge('OTP +84 ✓', 'emerald') : makeBadge('Chưa OTP', 'amber'),
          m.kycStatus && m.kycStatus !== 'unverified' ? makeBadge(drawerKycMeta.label, drawerKycMeta.variant) : null,
          m.isMinorUnder16 ? makeBadge(m.guardianVerifiedAt ? '<16 · Giám hộ ✓' : '<16 · Chưa giám hộ', 'cyan') : null,
          Number(m.vipTier) > 0 ? makeBadge(`VIP ${m.vipTier}`, 'gold') : null,
          m.isVfxTestAccount ? makeBadge('Test VFX (0 xu)', 'cyan') : null,
          m.e2eeEnabled ? makeBadge('E2EE 🔒 Bật', 'emerald') : null,
        ].filter(Boolean);
        badgesEl.replaceChildren(...badgeNodes);
      }

      const lastSessionIp = m.lastIp || sessions.find((s) => s.ip)?.ip || 'Chưa ghi nhận';
      const uniqueIps = Array.isArray(m.uniqueIps) && m.uniqueIps.length > 0
        ? m.uniqueIps
        : (lastSessionIp !== 'Chưa ghi nhận' ? [lastSessionIp] : []);
      const hasValidIp = lastSessionIp !== 'Chưa ghi nhận';

      const ipInfoItem = el(
        'div',
        { className: 'info-item' },
        el('span', { className: 'info-item-label', text: 'Địa chỉ IP đăng nhập thật (Cloudflare Verified)' }),
        el(
          'div',
          { className: 'title-with-pill' },
          el('span', {
            className: 'info-item-value mono pii-value',
            text: uniqueIps.length > 1
              ? `${lastSessionIp} (+${uniqueIps.length - 1} IP khác) · ${devices.length} thiết bị`
              : `${lastSessionIp} · ${devices.length} thiết bị`,
          }),
          hasValidIp
            ? el('button', {
                type: 'button',
                className: 'btn btn-ghost btn-xs',
                text: 'Sao chép IP',
                onClick: () => {
                  navigator.clipboard?.writeText(lastSessionIp).then(
                    () => showToast('Đã sao chép địa chỉ IP thật', maskPiiDisplay(lastSessionIp, 'ip')),
                    () => showToast('Không thể sao chép vào clipboard', 'Trình duyệt từ chối quyền clipboard.', 'warn'),
                  );
                },
              })
            : null,
          hasValidIp
            ? el('button', {
                type: 'button',
                className: 'btn btn-danger btn-xs',
                text: 'Chặn IP này',
                onClick: () => openQuickBanIpModal(lastSessionIp, `Chặn IP thành viên @${m.username} (${m.id}) từ hồ sơ quản trị`),
              })
            : null,
        ),
      );

      const emailInfoItem = el(
        'div',
        { className: 'info-item' },
        el('span', { className: 'info-item-label', text: 'Email đăng ký (Đầy đủ)' }),
        el(
          'div',
          { className: 'title-with-pill' },
          el('span', { className: 'info-item-value mono pii-value', text: m.email || 'Chưa đăng ký email' }),
          m.email
            ? el('button', {
                type: 'button',
                className: 'btn btn-ghost btn-xs',
                text: 'Sao chép',
                onClick: () => {
                  navigator.clipboard?.writeText(m.email).then(
                    () => showToast('Đã sao chép Email đăng ký', maskPiiDisplay(m.email, 'email')),
                    () => showToast('Không thể sao chép vào clipboard', 'Trình duyệt từ chối quyền clipboard.', 'warn'),
                  );
                },
              })
            : null,
        ),
      );

      // Profile Overview Section
      const profileSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: 'Thông tin đầy đủ người dùng & Tuân thủ NĐ 147 (Ẩn mật khẩu)' })),
        el(
          'div',
          { className: 'info-grid' },
          emailInfoItem,
          makeInfoItem('Mật khẩu tài khoản', '🔒 Đã ẩn tuyệt đối (chỉ lưu mã băm 1 chiều — bảo vệ quyền riêng tư)'),
          makeInfoItem('Nguồn đăng ký & Xác thực', `${m.provider || '—'}${m.verificationMethod ? ` · ${m.verificationMethod}` : ''}`),
          makeInfoItem('Tiểu sử (Bio)', m.bio && String(m.bio).trim() ? m.bio : 'Chưa cập nhật'),
          makeInfoItem('Ngày giờ tạo nick (VN)', formatVnDateTime(m.createdAt, true), true),
          makeInfoItem(
            'Trạng thái hoạt động (từ lúc ngừng / đăng xuất)',
            m.isOnline
              ? formatExactActivityAgo(m.lastSeenAt, { isOnline: true, platforms: m.onlinePlatforms })
              : `Ngoại tuyến · ${formatExactActivityAgo(m.lastSeenAt, { nowMs: nowServerMs() })}`,
          ),
          makeInfoItem(
            'Lần hoạt động cuối & Đăng xuất (VN)',
            m.lastLogoutAt
              ? `Cuối: ${formatVnDateTime(m.lastSeenAt, true)} · Đăng xuất: ${formatVnDateTime(m.lastLogoutAt, true)}`
              : `Cuối: ${formatVnDateTime(m.lastSeenAt, true)} (chưa ghi nhận đăng xuất)`,
            true,
          ),
          makeInfoItem('Số điện thoại (+84)', m.phoneE164 ? `${m.phoneE164}${m.phoneVerifiedAt ? ` · OTP ${formatVnDateTime(m.phoneVerifiedAt)}` : ''}` : 'Chưa xác thực', true, true),
          makeInfoItem('KYC 18+', `${m.kycStatus}${m.kycFullName ? ` · ${m.kycFullName}` : ''}${m.age18Verified ? ' (18+ ✓)' : ''}${m.kycVerifiedAt ? ` · ${formatVnDateTime(m.kycVerifiedAt)}` : ''}`, false, true),
          makeInfoItem('Giám hộ (<16 tuổi)', m.isMinorUnder16 ? `${m.guardianPhoneE164 || 'Chưa có'} ${m.guardianVerifiedAt ? '(Đã duyệt)' : '(Chưa duyệt)'}` : 'Không áp dụng (>=16)', false, Boolean(m.isMinorUnder16)),
          makeInfoItem('Ví Kim cương & Sao', `${m.isUnlimitedDiamonds ? '∞ Vô hạn' : fmtNum(m.diamonds)} 💎 · ${fmtNum(m.stars)} ⭐${m.isVfxTestAccount ? ' (Tài khoản test VFX 0 xu)' : ''}`),
          makeInfoItem('Cấp độ & VIP', `Lv.${m.level} (${fmtNum(m.xp)} XP) · VIP ${m.vipTier} (Nạp ${fmtNum(m.vipRechargedDiamonds || m.vipPoints)} 💎 · Tiêu ${fmtNum(m.vipLifetimeSpent || 0)} 💎)`),
          makeInfoItem('Mã hóa DM Đầu cuối (E2EE)', m.e2eeEnabled ? `🔒 Đã bật (v${m.e2eeKeyVersion || 1}) · ${String(m.e2eeKeyFingerprint || '').slice(0, 16)}…` : 'Chưa tạo khóa E2EE', true),
          makeInfoItem('Mạng xã hội', `${fmtNum(m.postsCount)} bài viết · ${fmtNum(m.followersCount)} followers · ${fmtNum(m.followingCount)} following`),
          makeInfoItem('Tổng giờ Live / Hôm nay', `${formatDurationHoursMin(m.totalLiveSeconds)} tổng · ${formatDurationHoursMin(m.todayLiveSeconds)} hôm nay`),
          ipInfoItem,
          makeInfoItem('Vai trò & Trạng thái', `${m.role || 'user'}${m.ghostMode ? ' · Ẩn danh Ghost' : ''}`),
        ),
      );

      // Quick Actions Section
      const actionsSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: 'Thao tác Quản trị nhanh (Ghi Audit SHA-256)' })),
        buildDrawerQuickForms(m, pr),
      );

      // Rooms Section
      const roomsSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Lịch sử phiên Live (${rooms.length})` })),
        renderDrawerTable(
          ['Phòng', 'Thời gian', 'Thời lượng', 'Peak / Quà'],
          rooms.map((r) =>
            el(
              'tr',
              {},
              el(
                'td',
                {},
                el('div', { className: 'cell-stack' }, el('span', { className: 'cell-primary', text: r.title }), r.status === 'live' ? makeBadge('ĐANG LIVE', 'emerald') : el('span', { className: 'cell-secondary', text: r.endReason || r.topic || '—' })),
              ),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(r.startedAt) }),
              el('td', { className: 'mono', text: formatDurationHms(r.durationSeconds) }),
              el('td', { className: 'num', text: `${fmtNum(r.peakListeners)} / ${fmtNum(r.giftDiamondTotal)} 💎` }),
            ),
          ),
          'Thành viên chưa mở phiên Live nào.',
        ),
      );

      // Transactions Section
      const txnsSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Lịch sử giao dịch ví & quà (${txns.length})` })),
        renderDrawerTable(
          ['Thời gian', 'Loại', 'Biến động', 'Số dư sau', 'Mô tả'],
          txns.map((t) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(t.createdAt) }),
              el('td', {}, makeBadge(t.type, 'muted')),
              el('td', { className: 'num cell-highlight', text: `${t.amount > 0 ? '+' : ''}${fmtNum(t.amount)} ${t.currency || ''}` }),
              el('td', { className: 'num', text: fmtNum(t.balanceAfter) }),
              el('td', { className: 'cell-secondary', text: t.description || '—' }),
            ),
          ),
          'Chưa có giao dịch ví nào.',
        ),
      );

      // Devices & IPs Section
      const devicesSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Thiết bị đã đăng ký (${devices.length})` })),
        renderDrawerTable(
          ['Mã thiết bị', 'Nền tảng', 'Phiên bản App', 'Lần thấy cuối'],
          devices.map((d) =>
            el(
              'tr',
              {},
              el('td', {}, el('code', { text: String(d.deviceId || '').slice(0, 18) })),
              el('td', { text: d.platform || '—' }),
              el('td', { className: 'mono cell-secondary', text: d.appVersion || '—' }),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(d.lastSeenAt, true) }),
            ),
          ),
          'Chưa ghi nhận thiết bị di động nào.',
        ),
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Tất cả địa chỉ IP thật đã ghi nhận (${uniqueIps.length})` })),
        renderDrawerTable(
          ['Địa chỉ IP (Cloudflare Verified)', 'Vai trò', 'Thao tác nhanh'],
          uniqueIps.map((ip, idx) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-primary pii-value', text: ip }),
              el('td', {}, idx === 0 ? makeBadge('IP mới nhất / Đang dùng', 'emerald') : makeBadge('IP lịch sử', 'muted')),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'title-with-pill' },
                  el('button', {
                    type: 'button',
                    className: 'btn btn-ghost btn-xs',
                    text: 'Sao chép',
                    onClick: () => {
                      navigator.clipboard?.writeText(ip).then(
                        () => showToast('Đã sao chép IP', maskPiiDisplay(ip, 'ip')),
                        () => showToast('Không thể sao chép vào clipboard', 'Trình duyệt từ chối quyền clipboard.', 'warn'),
                      );
                    },
                  }),
                  el('button', {
                    type: 'button',
                    className: 'btn btn-danger-outline btn-xs',
                    text: 'Chặn IP',
                    onClick: () => openQuickBanIpModal(ip),
                  }),
                ),
              ),
            ),
          ),
          'Chưa ghi nhận địa chỉ IP nào cho thành viên này.',
        ),
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `IP & Phiên đăng nhập gần đây (${sessions.length})` })),
        renderDrawerTable(
          ['IP đăng nhập', 'Nền tảng / Thiết bị', 'Thời điểm', 'Trạng thái', 'Tường lửa'],
          sessions.map((s) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-primary pii-value', text: s.ip || '—' }),
              el(
                'td',
                {},
                el('div', { className: 'cell-stack' }, el('span', { text: s.platform || '—' }), el('span', { className: 'cell-secondary', text: (s.userAgent || '').slice(0, 60) })),
              ),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(s.createdAt) }),
              el('td', {}, s.revoked ? makeBadge('Đã thu hồi', 'muted') : makeBadge('Hoạt động', 'emerald')),
              el(
                'td',
                {},
                s.ip
                  ? el('button', {
                      type: 'button',
                      className: 'btn btn-danger-outline btn-xs',
                      text: 'Chặn IP',
                      onClick: () => openQuickBanIpModal(s.ip),
                    })
                  : el('span', { className: 'cell-secondary', text: '—' }),
              ),
            ),
          ),
          'Chưa có lịch sử phiên đăng nhập.',
        ),
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Nhật ký Audit đăng nhập (${loginAudits.length})` })),
        renderDrawerTable(
          ['Hành động', 'IP thật', 'Trình duyệt / Thiết bị', 'Thời điểm', 'Tường lửa'],
          loginAudits.map((a) =>
            el(
              'tr',
              {},
              el('td', {}, makeBadge(a.action || 'login', 'cyan')),
              el('td', { className: 'mono cell-primary pii-value', text: a.ip || '—' }),
              el('td', { className: 'cell-secondary', text: (a.userAgent || '—').slice(0, 64) }),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(a.createdAt, true) }),
              el(
                'td',
                {},
                a.ip
                  ? el('button', {
                      type: 'button',
                      className: 'btn btn-danger-outline btn-xs',
                      text: 'Chặn IP',
                      onClick: () => openQuickBanIpModal(a.ip),
                    })
                  : el('span', { className: 'cell-secondary', text: '—' }),
              ),
            ),
          ),
          'Chưa có nhật ký audit đăng nhập.',
        ),
      );

      // Reports & Feedback Section
      const relatedRows = [
        ...reportsAgainst.map((r) =>
          el(
            'tr',
            {},
            el('td', {}, makeBadge('Bị báo cáo', 'crimson')),
            el('td', { className: 'mono cell-secondary', text: formatVnDateTime(r.createdAt) }),
            el('td', { text: r.reason }),
            el('td', {}, makeBadge(r.status, r.status === 'pending' ? 'amber' : 'muted')),
          ),
        ),
        ...reportsBy.map((r) =>
          el(
            'tr',
            {},
            el('td', {}, makeBadge('Đã gửi báo cáo', 'cyan')),
            el('td', { className: 'mono cell-secondary', text: formatVnDateTime(r.createdAt) }),
            el('td', { text: `${r.target_label || ''}: ${r.reason}` }),
            el('td', {}, makeBadge(r.status, 'muted')),
          ),
        ),
        ...feedbacks.map((f) =>
          el(
            'tr',
            {},
            el('td', {}, makeBadge('Góp ý', 'gold')),
            el('td', { className: 'mono cell-secondary', text: formatVnDateTime(f.createdAt) }),
            el('td', { text: `${f.subject}: ${f.content}` }),
            el('td', {}, makeBadge(f.status, 'muted')),
          ),
        ),
      ];

      const relatedSection = el(
        'section',
        { className: 'drawer-section' },
        el('div', { className: 'drawer-section-head' }, el('h4', { text: `Báo cáo & Góp ý liên quan (${relatedRows.length})` })),
        renderDrawerTable(['Phân loại', 'Thời gian', 'Nội dung', 'Trạng thái'], relatedRows, 'Không có báo cáo hoặc góp ý liên quan.'),
      );

      if (bodyEl) {
        bodyEl.replaceChildren(profileSection, actionsSection, roomsSection, txnsSection, devicesSection, relatedSection);
      }
    } catch (err) {
      if (bodyEl) {
        bodyEl.replaceChildren(el('div', { className: 'error-box', text: `Không thể tải hồ sơ: ${err.message}` }));
      }
    }
  }

  document.getElementById('drawer-close-btn')?.addEventListener('click', closeMemberDrawer);
  document.getElementById('member-drawer-backdrop')?.addEventListener('click', closeMemberDrawer);

  // =========================================================================
  // TAB 4: REPORTS & USER FEEDBACK INBOX
  // =========================================================================

  function openResolveReportModal(r) {
    openActionModal({
      title: 'Xử lý Báo cáo Vi phạm',
      subtitle: `${r.targetType}: ${r.targetLabel} · Lý do: ${r.reason}`,
      warning: 'Chọn biện pháp xử lý phù hợp (dừng phòng, xóa bài, khóa tài khoản nếu vi phạm nghiêm trọng). Thao tác được ghi Audit SHA-256.',
      submitLabel: 'Lưu kết quả xử lý',
      submitVariant: 'gold',
      fields: [
        {
          name: 'status',
          label: 'Trạng thái kết luận',
          type: 'select',
          value: 'resolved',
          options: [
            { value: 'resolved', label: 'Đã xử lý (resolved)' },
            { value: 'dismissed', label: 'Từ chối / Không vi phạm (dismissed)' },
          ],
        },
        {
          name: 'action',
          label: 'Biện pháp chế tài áp dụng',
          type: 'select',
          value: 'none',
          options: [
            { value: 'none', label: 'Không áp dụng chế tài (none)' },
            { value: 'warn', label: 'Gửi cảnh cáo (warn)' },
            { value: 'stop_room', label: 'Dừng phòng Live ngay (stop_room)' },
            { value: 'delete_post', label: 'Xóa bài viết vi phạm (delete_post)' },
            { value: 'ban_user', label: 'Khóa tài khoản vi phạm (ban_user)' },
          ],
        },
        {
          name: 'reason',
          label: 'Lý do & ghi chú xử lý bắt buộc',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ghi rõ kết quả xác minh và căn cứ xử lý...',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/reports/${encodeURIComponent(r.id)}/resolve`, {
          method: 'POST',
          body: JSON.stringify({
            status: values.status,
            action: values.action,
            reason: values.reason.trim(),
          }),
        });
        showToast('Đã xử lý báo cáo vi phạm', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), loadReports()]);
      },
    });
  }

  function syncPendingReportBadges(pendingCount) {
    const count = Math.max(0, Number(pendingCount || 0));
    const subRep = document.getElementById('subbadge-reports');
    if (subRep) subRep.textContent = String(count);
    const pill = document.getElementById('reports-pending-pill');
    if (pill) {
      pill.textContent = `Chờ xử lý: ${count}`;
      pill.className = `badge ${count > 0 ? 'badge-crimson' : 'badge-emerald'}`;
    }
    const subFbCount = Number(document.getElementById('subbadge-feedback')?.textContent || 0);
    setNavBadge('badge-inbox-open', count + (Number.isFinite(subFbCount) ? subFbCount : 0));
  }

  async function executeQuickReportAction(r, action, buttons) {
    const payload = buildQuickReportResolutionPayload(r, action);
    buttons.forEach((btn) => {
      if (btn) btn.disabled = true;
    });
    try {
      const res = await apiFetch(`/api/v1/admin-portal/reports/${encodeURIComponent(r.id)}/resolve`, {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      const label =
        action === 'none'
          ? 'Đã bỏ qua báo cáo'
          : `Đã thực thi: ${getAvailableReportQuickActions(r).find((a) => a.action === action)?.label || action}`;
      showToast(label, `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
      await Promise.all([loadOverview(), loadReports()]);
    } catch (err) {
      showToast('Không thể xử lý báo cáo', sanitizeClientErrorMessage(err?.message, 'Lỗi xử lý báo cáo'), 'error');
      buttons.forEach((btn) => {
        if (btn) btn.disabled = false;
      });
    }
  }

  function renderReportTargetPreview(r) {
    const p = r.targetPreview;
    const typeLabel =
      r.targetType === 'room'
        ? 'Phòng Live'
        : r.targetType === 'post'
          ? 'Bài viết'
          : r.targetType === 'comment'
            ? 'Bình luận'
            : 'Người dùng';
    const badges = [makeBadge(typeLabel, 'cyan')];
    if (p?.kind === 'room') {
      badges.push(makeBadge(p.isLive ? `ĐANG LIVE · ${fmtNum(p.listenersCount)} nghe` : 'Đã kết thúc', p.isLive ? 'emerald' : 'muted'));
    } else if (p?.kind === 'post' || p?.kind === 'comment') {
      badges.push(makeBadge(p.deleted ? 'Đã xóa' : 'Đang hiển thị', p.deleted ? 'muted' : 'amber'));
    } else if (p?.kind === 'user' && p.isBanned) {
      badges.push(makeBadge('Đã khóa', 'crimson'));
    }

    const ownerLink =
      p?.ownerId
        ? el('button', {
            type: 'button',
            className: 'btn-link',
            text: `${p.ownerDisplayName || p.ownerUsername} (@${p.ownerUsername || p.ownerId})`,
            onClick: () => openMemberDrawer(p.ownerId),
          })
        : null;

    const previewText =
      p?.kind === 'room'
        ? `${p.title}${p.topic ? ` · Chủ đề: ${p.topic}` : ''}`
        : p?.kind === 'post' || p?.kind === 'comment'
          ? p.excerpt || r.targetLabel || r.targetId
          : r.targetLabel || r.targetId;

    const mediaLink = p?.mediaUrl ? makeSafeLink(p.mediaUrl, 'Xem media đính kèm') : null;

    return el(
      'div',
      { className: 'cell-stack' },
      el('div', { className: 'badge-row' }, ...badges),
      el(
        'div',
        { className: 'report-preview-box' },
        r.targetType === 'user' && p?.ownerId
          ? ownerLink
          : el('div', { className: 'report-preview-title', text: previewText }),
        r.targetType !== 'user' && ownerLink
          ? el('div', { className: 'report-preview-meta' }, el('span', { text: 'Chủ sở hữu:' }), ownerLink)
          : null,
        mediaLink,
      ),
    );
  }

  function renderReports(items, pendingCount) {
    if (pendingCount !== undefined && pendingCount !== null) {
      syncPendingReportBadges(pendingCount);
    }
    const tbody = document.getElementById('reports-tbody');
    if (!tbody) return;
    if (items.length === 0) {
      tbody.replaceChildren(makeEmptyRow(6, 'Không có báo cáo vi phạm nào phù hợp bộ lọc.'));
      return;
    }

    tbody.replaceChildren(
      ...items.map((r) => {
        const screenshotLink = makeSafeLink(r.screenshotUrl, 'Xem ảnh bằng chứng');
        const statusVariant = r.status === 'pending' ? 'amber' : r.status === 'resolved' ? 'emerald' : 'muted';

        let actionCellChild;
        if (r.status === 'pending') {
          const rowButtons = [];
          const quickButtons = getAvailableReportQuickActions(r).map((act) => {
            const btn = el('button', {
              type: 'button',
              className: `btn btn-xs ${act.variantClass}`,
              text: act.label,
              onClick: () => void executeQuickReportAction(r, act.action, rowButtons),
            });
            rowButtons.push(btn);
            return btn;
          });
          const customBtn = el('button', {
            type: 'button',
            className: 'btn btn-gold btn-xs',
            text: 'Tùy chỉnh…',
            onClick: () => openResolveReportModal(r),
          });
          rowButtons.push(customBtn);
          actionCellChild = el('div', { className: 'report-quick-actions' }, ...quickButtons, customBtn);
        } else {
          actionCellChild = el('span', { className: 'cell-secondary', text: r.resolvedAt ? formatVnDateTime(r.resolvedAt) : 'Đã đóng' });
        }

        return el(
          'tr',
          {},
          el('td', { className: 'mono cell-secondary', text: formatVnDateTime(r.createdAt) }),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('button', {
                type: 'button',
                className: 'btn-link',
                text: r.reporterDisplayName,
                onClick: () => openMemberDrawer(r.reporterId),
              }),
              el('span', { className: 'cell-secondary mono', text: `@${r.reporterUsername}` }),
            ),
          ),
          el('td', {}, renderReportTargetPreview(r)),
          el(
            'td',
            { className: 'cell-wrap' },
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-primary', text: formatReportReasonLabel(r.reason) }),
              r.description ? el('span', { className: 'cell-secondary', text: r.description }) : null,
              screenshotLink,
            ),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              makeBadge(r.status, statusVariant),
              r.resolutionAction && r.resolutionAction !== 'none' ? makeBadge(`Chế tài: ${r.resolutionAction}`, 'crimson') : null,
              r.adminNote ? el('span', { className: 'cell-secondary', text: r.adminNote }) : null,
            ),
          ),
          el('td', {}, actionCellChild),
        );
      }),
    );
  }

  async function loadReports() {
    const status = document.getElementById('reports-status-filter')?.value || 'all';
    const targetType = document.getElementById('reports-type-filter')?.value || 'all';
    const qs = new URLSearchParams({ status, targetType, limit: '100' });
    const data = await apiFetch(`/api/v1/admin-portal/reports?${qs.toString()}`);
    renderReports(data.items || [], data.pendingCount);
  }

  function openFeedbackStatusModal(f) {
    openActionModal({
      title: 'Phản hồi & Cập nhật Thư Góp Ý',
      subtitle: `${f.subject} · Người gửi: ${f.displayName}${f.username ? ` (@${f.username})` : ''}`,
      submitLabel: 'Lưu & Cập nhật',
      submitVariant: 'gold',
      fields: [
        {
          name: 'status',
          label: 'Trạng thái xử lý',
          type: 'select',
          value: f.status === 'open' ? 'resolved' : f.status,
          options: [
            { value: 'open', label: 'Đang mở (open)' },
            { value: 'reviewing', label: 'Đang xem xét (reviewing)' },
            { value: 'resolved', label: 'Đã xử lý / Đã phản hồi (resolved)' },
            { value: 'dismissed', label: 'Đóng / Từ chối (dismissed)' },
          ],
        },
        {
          name: 'adminNote',
          label: 'Nội dung phản hồi / Ghi chú quản trị (bắt buộc)',
          type: 'textarea',
          required: true,
          minLength: 3,
          value: f.adminNote || '',
          placeholder: 'Nhập câu trả lời gửi người dùng hoặc ghi chú nội bộ...',
        },
        {
          name: 'notifyUser',
          label: 'Gửi thông báo phản hồi về app cho người dùng',
          type: 'checkbox',
          value: Boolean(f.userId),
          disabled: !f.userId,
          helpText: f.userId
            ? 'Người dùng sẽ nhận thông báo trực tiếp trong mục Thông báo trên ứng dụng DNK Radio.'
            : 'Thư này gửi dưới dạng khách (chưa có tài khoản) nên không thể đẩy thông báo in-app.',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/feedback/${encodeURIComponent(f.id)}/status`, {
          method: 'POST',
          body: JSON.stringify({
            status: values.status,
            adminNote: values.adminNote.trim(),
            notifyUser: Boolean(values.notifyUser && f.userId),
          }),
        });
        showToast('Đã cập nhật thư góp ý', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), loadFeedback()]);
      },
    });
  }

  function renderFeedback(items) {
    const tbody = document.getElementById('feedback-tbody');
    if (!tbody) return;
    if (items.length === 0) {
      tbody.replaceChildren(makeEmptyRow(6, 'Hộp thư góp ý hiện đang trống.'));
      return;
    }

    tbody.replaceChildren(
      ...items.map((f) => {
        const screenshotLink = makeSafeLink(f.screenshotUrl, 'Xem ảnh đính kèm');
        const stVariant = f.status === 'open' ? 'amber' : f.status === 'reviewing' ? 'cyan' : f.status === 'resolved' ? 'emerald' : 'muted';
        return el(
          'tr',
          {},
          el('td', { className: 'mono cell-secondary', text: formatVnDateTime(f.createdAt) }),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              f.userId
                ? el('button', {
                    type: 'button',
                    className: 'btn-link',
                    text: f.displayName,
                    onClick: () => openMemberDrawer(f.userId),
                  })
                : el('span', { className: 'cell-primary', text: f.displayName }),
              f.username ? el('span', { className: 'cell-secondary mono', text: `@${f.username}` }) : null,
              f.email ? el('span', { className: 'cell-secondary pii-value', text: f.email }) : null,
              f.contact ? el('span', { className: 'cell-secondary pii-value', text: `Liên hệ: ${f.contact}` }) : null,
            ),
          ),
          el(
            'td',
            { className: 'cell-wrap' },
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-primary', text: f.subject }),
              el('span', { className: 'cell-secondary', text: f.content }),
              screenshotLink,
            ),
          ),
          el('td', {}, makeBadge(f.status, stVariant)),
          el(
            'td',
            { className: 'cell-wrap' },
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-secondary', text: f.adminNote || '—' }),
              f.resolvedBy ? el('span', { className: 'cell-secondary mono', text: `Bởi ${f.resolvedBy}` }) : null,
            ),
          ),
          el(
            'td',
            {},
            el('button', {
              type: 'button',
              className: 'btn btn-gold btn-xs',
              text: 'Phản hồi / Cập nhật',
              onClick: () => openFeedbackStatusModal(f),
            }),
          ),
        );
      }),
    );
  }

  async function loadFeedback() {
    const status = document.getElementById('feedback-status-filter')?.value || 'all';
    const qs = new URLSearchParams({ status, limit: '100' });
    const data = await apiFetch(`/api/v1/admin-portal/feedback?${qs.toString()}`);
    renderFeedback(data.items || []);
  }

  // =========================================================================
  // TAB 5: DJ STAR CASHOUTS
  // =========================================================================

  function openCashoutReviewModal(c, decision) {
    const isApprove = decision === 'approved';
    const bankAcctDisplay = privacyModeEnabled ? maskPiiDisplay(c.bankAccountMasked, 'bank') : c.bankAccountMasked;
    openActionModal({
      title: isApprove ? 'Duyệt Chi Lệnh Rút Sao DJ' : 'Từ Chối Lệnh Rút Sao DJ',
      subtitle: `DJ @${c.username || c.userId} · ${fmtNum(c.starsDebited)} ⭐ = ${fmtVnd(c.payoutVnd)} · ${c.bankCode} ${bankAcctDisplay}`,
      warning: isApprove
        ? 'Xác nhận đã đối soát sổ cái Sao và thông tin KYC 18+ hợp lệ trước khi duyệt chuyển khoản.'
        : 'Khi từ chối, hệ thống sẽ tự động hoàn lại toàn bộ số Sao vào ví DJ trong giao dịch nguyên tử.',
      submitLabel: isApprove ? 'Xác nhận Duyệt chi' : 'Xác nhận Từ chối & Hoàn Sao',
      submitVariant: isApprove ? 'emerald' : 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do đối soát / kiểm toán (bắt buộc)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: isApprove
            ? 'Ví dụ: Đã đối soát sổ cái Sao & CCCD KYC 18+ hợp lệ'
            : 'Ví dụ: Sai thông tin chủ tài khoản ngân hàng, hoàn Sao',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/cashouts/${encodeURIComponent(c.id)}/review`, {
          method: 'POST',
          body: JSON.stringify({ decision, reason: values.reason.trim() }),
        });
        showToast(
          isApprove ? 'Đã duyệt chi lệnh rút Sao' : 'Đã từ chối và hoàn Sao về ví DJ',
          `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`,
        );
        await Promise.all([loadOverview(), loadCashouts()]);
      },
    });
  }

  function renderCashouts() {
    const filter = document.getElementById('cashouts-status-filter')?.value || 'all';
    const rows = filter === 'all' ? cachedCashouts : cachedCashouts.filter((c) => c.status === filter);
    const tbody = document.getElementById('cashouts-tbody');
    if (!tbody) return;
    if (rows.length === 0) {
      tbody.replaceChildren(makeEmptyRow(8, 'Không có lệnh rút Sao nào phù hợp bộ lọc.'));
      return;
    }

    tbody.replaceChildren(
      ...rows.map((c) => {
        const stVariant = c.status === 'pending' ? 'amber' : c.status === 'approved' ? 'emerald' : 'crimson';
        return el(
          'tr',
          {},
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('code', { text: String(c.id).slice(0, 12) }),
              el('span', { className: 'cell-secondary mono', text: formatVnDateTime(c.createdAt) }),
            ),
          ),
          el(
            'td',
            {},
            el('button', {
              type: 'button',
              className: 'btn-link',
              text: `@${c.username || c.userId}`,
              onClick: () => openMemberDrawer(c.userId),
            }),
          ),
          el(
            'td',
            {},
            c.kycVerified
              ? makeBadge('Đã KYC 18+ ✓', 'emerald')
              : el(
                  'div',
                  { className: 'action-group' },
                  makeBadge('Chưa KYC', 'crimson'),
                  el('button', {
                    type: 'button',
                    className: 'btn btn-ghost btn-xs',
                    text: 'Xét KYC',
                    onClick: () => openMemberDrawer(c.userId),
                  }),
                ),
          ),
          el('td', { className: 'num', text: `${fmtNum(c.starsDebited)} ⭐` }),
          el('td', { className: 'num cell-highlight', text: fmtVnd(c.payoutVnd) }),
          el('td', { className: 'mono pii-value', text: `${c.bankCode} · ${c.bankAccountMasked}` }),
          el('td', {}, makeBadge(c.status, stVariant)),
          el(
            'td',
            {},
            c.status === 'pending'
              ? el(
                  'div',
                  { className: 'action-group' },
                  el('button', {
                    type: 'button',
                    className: 'btn btn-emerald btn-xs',
                    text: 'Duyệt chi',
                    onClick: () => openCashoutReviewModal(c, 'approved'),
                  }),
                  el('button', {
                    type: 'button',
                    className: 'btn btn-danger btn-xs',
                    text: 'Từ chối',
                    onClick: () => openCashoutReviewModal(c, 'rejected'),
                  }),
                )
              : el('span', { className: 'cell-secondary', text: c.reviewReason || '—' }),
          ),
        );
      }),
    );
  }

  async function loadCashouts() {
    const data = await apiFetch('/api/v1/admin-portal/cashouts');
    cachedCashouts = data.items || [];
    renderCashouts();
  }

  // =========================================================================
  // TAB 6: PERMANENT IP BAN FIREWALL
  // =========================================================================

  function openQuickBanIpModal(ip, defaultReason = '') {
    const ipDisplay = privacyModeEnabled ? maskPiiDisplay(ip, 'ip') : ip;
    openActionModal({
      title: `Chặn Vĩnh Viễn Địa Chỉ IP`,
      subtitle: `IP mục tiêu: ${ipDisplay}`,
      warning: 'IP này sẽ lập tức bị chặn HTTP 403 trên toàn bộ cổng quản trị và hệ thống DNK Radio (bao gồm ngắt mọi kết nối realtime).',
      submitLabel: 'Chặn IP Vĩnh Viễn',
      submitVariant: 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do chặn vĩnh viễn (bắt buộc)',
          type: 'textarea',
          required: true,
          minLength: 3,
          value: defaultReason,
          placeholder: 'Ví dụ: Phát hiện dò quét mật khẩu / truy cập trái phép',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch('/api/v1/admin-portal/ip-bans', {
          method: 'POST',
          body: JSON.stringify({ ip, reason: values.reason.trim() }),
        });
        const shownIp = privacyModeEnabled ? maskPiiDisplay(res.ip, 'ip') : res.ip;
        showToast(`Đã chặn vĩnh viễn IP ${shownIp}`, `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), activeTab === 'firewall' ? loadFirewall() : Promise.resolve()]);
      },
    });
  }

  function openUnbanIpModal(ban) {
    const ipDisplay = privacyModeEnabled ? maskPiiDisplay(ban.ip, 'ip') : ban.ip;
    openActionModal({
      title: 'Gỡ Chặn Vĩnh Viễn Địa Chỉ IP',
      subtitle: `IP: ${ipDisplay} · Bị chặn bởi: ${ban.bannedBy}`,
      warning: 'Gỡ chặn sẽ cho phép địa chỉ IP này truy cập lại trang đăng nhập cổng quản trị và xóa bộ đếm đăng nhập sai trước đó.',
      submitLabel: 'Xác nhận Gỡ chặn IP',
      submitVariant: 'emerald',
      fields: [
        {
          name: 'reason',
          label: 'Lý do gỡ chặn (bắt buộc)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Đã xác minh là IP văn phòng mới của quản trị viên',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/ip-bans/${encodeURIComponent(ban.ip)}/unban`, {
          method: 'POST',
          body: JSON.stringify({ reason: values.reason.trim() }),
        });
        const shownIp = privacyModeEnabled ? maskPiiDisplay(res.ip, 'ip') : res.ip;
        showToast(`Đã gỡ chặn IP ${shownIp}`, `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        await Promise.all([loadOverview(), loadFirewall()]);
      },
    });
  }

  function renderFirewall(data) {
    const policy = data?.policy || { maxFailures: 5, windowMinutes: 5 };
    const policyText = document.getElementById('firewall-policy-text');
    if (policyText) {
      policyText.textContent = `Nhập sai quá ${policy.maxFailures} lần trong ${policy.windowMinutes} phút sẽ tự động CHẶN VĨNH VIỄN địa chỉ IP trên cả giao diện và API cổng quản trị.`;
    }

    const bans = Array.isArray(data?.bans) ? data.bans : [];
    const failures = Array.isArray(data?.recentFailures) ? data.recentFailures : [];

    const bansBody = document.getElementById('ip-bans-tbody');
    if (bansBody) {
      if (bans.length === 0) {
        bansBody.replaceChildren(makeEmptyRow(8, 'Chưa có địa chỉ IP nào bị tường lửa chặn.'));
      } else {
        bansBody.replaceChildren(
          ...bans.map((b) =>
            el(
              'tr',
              {},
              el('td', {}, el('code', { className: 'pii-value', text: b.ip })),
              el('td', {}, b.isActive ? makeBadge('ĐANG CHẶN VĨNH VIỄN', 'crimson') : makeBadge('Đã gỡ chặn', 'muted')),
              el('td', { className: 'num', text: fmtNum(b.failedAttempts) }),
              el('td', { className: 'mono cell-secondary', text: b.lastUsername || '—' }),
              el('td', { className: 'cell-wrap cell-secondary', text: b.reason }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'mono', text: formatVnDateTime(b.bannedAt, true) }),
                  el('span', { className: 'cell-secondary', text: `Bởi: ${b.bannedBy}` }),
                ),
              ),
              el(
                'td',
                { className: 'cell-secondary' },
                b.unbannedAt ? `${b.unbannedBy || ''} · ${formatVnDateTime(b.unbannedAt)}` : '—',
              ),
              el(
                'td',
                {},
                b.isActive
                  ? el('button', {
                      type: 'button',
                      className: 'btn btn-emerald btn-xs',
                      text: 'Gỡ chặn IP',
                      onClick: () => openUnbanIpModal(b),
                    })
                  : el('button', {
                      type: 'button',
                      className: 'btn btn-danger-outline btn-xs',
                      text: 'Chặn lại',
                      onClick: () => openQuickBanIpModal(b.ip),
                    }),
              ),
            ),
          ),
        );
      }
    }

    const failBody = document.getElementById('login-failures-tbody');
    if (failBody) {
      if (failures.length === 0) {
        failBody.replaceChildren(makeEmptyRow(5, 'Chưa ghi nhận lần đăng nhập sai nào gần đây.'));
      } else {
        failBody.replaceChildren(
          ...failures.map((f) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(f.createdAt, true) }),
              el('td', {}, el('code', { className: 'pii-value', text: f.ip })),
              el('td', { className: 'mono', text: f.username }),
              el('td', { className: 'cell-secondary', text: f.reason }),
              el(
                'td',
                {},
                el('button', {
                  type: 'button',
                  className: 'btn btn-danger-outline btn-xs',
                  text: 'Chặn IP này',
                  onClick: () => openQuickBanIpModal(f.ip),
                }),
              ),
            ),
          ),
        );
      }
    }
  }

  function openUnquarantineIpModal(ip) {
    const ipDisplay = privacyModeEnabled ? maskPiiDisplay(ip, 'ip') : ip;
    openActionModal({
      title: `Gỡ cách ly APT cho IP ${ipDisplay}`,
      subtitle: 'Hành động được ghi nhận vào sổ cái SHA-256 admin_audit_logs.',
      submitLabel: 'Gỡ cách ly IP',
      submitVariant: 'gold',
      fields: [
        {
          name: 'reason',
          label: 'Lý do gỡ cách ly',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Đã xác minh IP hợp lệ của đối tác/người dùng...',
        },
      ],
      onSubmit: async (values) => {
        await apiFetch('/api/v1/admin-portal/security-fortress/unquarantine', {
          method: 'POST',
          body: JSON.stringify({ ip, reason: values.reason.trim() }),
        });
        const shownIp = privacyModeEnabled ? maskPiiDisplay(ip, 'ip') : ip;
        showToast(`Đã gỡ cách ly IP ${shownIp}`, 'Trạng thái APT Fortress đã được cập nhật.');
        await loadFirewall();
      },
    });
  }

  function renderFortressTelemetry(snapshot) {
    const summary = formatFortressTelemetrySummary(snapshot);
    const shields = snapshot?.shields || {};
    const intrusion = snapshot?.intrusion || {};
    const kpiGrid = document.getElementById('fortress-kpi-grid');
    if (kpiGrid) {
      kpiGrid.replaceChildren(
        makeKpiCard('IP Đang Cách Ly APT', String(summary.activeQuarantined), 'Tự động cách ly lũy tiến (15m → 60m → 24h)', summary.activeQuarantined > 0 ? 'rose' : 'emerald'),
        makeKpiCard('Tổng Đòn Tấn Công Bị Chặn', String(summary.totalStrikes), `Ngưỡng cách ly: ${Number(shields.intrusionQuarantineThreshold || 8)} điểm`, summary.totalStrikes > 0 ? 'amber' : 'emerald'),
        makeKpiCard('Tải Lên 24h (Anti-Leech)', `${summary.uploadsCount24h} tệp`, `${summary.uploadsMb24h} · Giới hạn ${Number(shields.uploadQuotaRegularMb24h || 60)}/${Number(shields.uploadQuotaVipMb24h || 80)} MB`, 'sky'),
        makeKpiCard('Đăng Ký 24h (IP Cap)', `${summary.signupsCount24h} TK`, `${summary.uniqueSignupIps24h} IP · Tối đa ${Number(shields.signupIpDailyLimit || 3)} TK/IP/24h`, 'gold'),
      );
    }

    const shieldsRow = document.getElementById('fortress-shields-row');
    if (shieldsRow) {
      shieldsRow.replaceChildren(
        el('span', { className: 'badge badge-emerald', text: `Cloudflare Edge: ${String(shields.cloudflareEdgeShieldHost || 'https://app.dunukha.store')}` }),
        el('span', {
          className: summary.edgeOriginLockArmed ? 'badge badge-emerald' : 'badge badge-amber',
          text: summary.edgeOriginLockArmed ? 'Edge Origin Lock: ARMED' : 'Edge Origin Lock: STANDBY (EDGE_ORIGIN_SECRET)',
        }),
        el('span', {
          className: summary.turnstileArmed ? 'badge badge-emerald' : 'badge badge-amber',
          text: summary.turnstileArmed ? 'Cloudflare Turnstile: ARMED' : 'Cloudflare Turnstile: STANDBY (TURNSTILE_SECRET)',
        }),
        el('span', {
          className: summary.antiHotlinkActive ? 'badge badge-emerald' : 'badge badge-rose',
          text: summary.antiHotlinkActive ? 'Anti-Hotlink CORP: ACTIVE' : 'Anti-Hotlink: OFF',
        }),
        el('span', {
          className: summary.deepJsonGuardActive ? 'badge badge-emerald' : 'badge badge-rose',
          text: 'Deep-JSON / Proto-Pollution / HPP: ACTIVE',
        }),
      );
    }

    const qBody = document.getElementById('fortress-quarantine-tbody');
    const qList = Array.isArray(intrusion.quarantinedIps) ? intrusion.quarantinedIps : [];
    if (qBody) {
      if (qList.length === 0) {
        qBody.replaceChildren(makeEmptyRow(7, 'Không có địa chỉ IP nào đang bị cách ly bởi APT Fortress.'));
      } else {
        qBody.replaceChildren(
          ...qList.map((item) =>
            el(
              'tr',
              {},
              el('td', {}, el('code', { className: 'pii-value', text: String(item.ip || '') })),
              el('td', {}, el('span', { className: 'badge badge-rose', text: `Tier ${Number(item.tier || 1)}` })),
              el('td', { className: 'mono', text: `${Number(item.points || 0)} pts (${Number(item.strikes || 0)})` }),
              el('td', { className: 'mono cell-secondary', text: String(item.lastVector || '') }),
              el('td', { className: 'mono cell-secondary', text: String(item.lastPath || '/') }),
              el('td', { className: 'mono', text: `${Number(item.remainingSec || 0)}s` }),
              el(
                'td',
                {},
                el('button', {
                  type: 'button',
                  className: 'btn btn-ghost btn-xs',
                  text: 'Gỡ cách ly',
                  onClick: () => openUnquarantineIpModal(String(item.ip || '')),
                }),
              ),
            ),
          ),
        );
      }
    }

    const eBody = document.getElementById('fortress-events-tbody');
    const evList = Array.isArray(intrusion.recentEvents) ? intrusion.recentEvents : [];
    if (eBody) {
      if (evList.length === 0) {
        eBody.replaceChildren(makeEmptyRow(6, 'Chưa ghi nhận sự kiện tấn công nào trong phiên hiện tại.'));
      } else {
        eBody.replaceChildren(
          ...evList.slice(0, 20).map((ev) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(ev.at, true) }),
              el('td', {}, el('code', { className: 'pii-value', text: String(ev.ip || '') })),
              el('td', { className: 'mono', text: String(ev.vector || '') }),
              el('td', { className: 'mono', text: `+${Number(ev.points || 0)} / ${Number(ev.totalPoints || 0)}` }),
              el('td', { className: 'mono cell-secondary', text: String(ev.path || '/') }),
              el(
                'td',
                {},
                el('span', {
                  className: ev.quarantined ? 'badge badge-rose' : 'badge badge-amber',
                  text: ev.quarantined ? 'QUARANTINED' : 'STRIKE',
                }),
              ),
            ),
          ),
        );
      }
    }
  }

  async function loadFirewall() {
    const [data, fortress] = await Promise.all([
      apiFetch('/api/v1/admin-portal/ip-bans'),
      apiFetch('/api/v1/admin-portal/security-fortress').catch(() => null),
    ]);
    renderFirewall(data);
    if (fortress) renderFortressTelemetry(fortress);
  }

  // =========================================================================
  // TAB 7: REAL APP GIFTS TELEMETRY & ECONOMICS
  // =========================================================================

  function renderGiftsStats(items) {
    const kpiGrid = document.getElementById('gifts-kpi-grid');
    const enabledCount = items.filter((g) => g.enabled).length;
    const totalSends = items.reduce((a, g) => a + Number(g.sendCount || 0), 0);
    const totalQty = items.reduce((a, g) => a + Number(g.quantityTotal || 0), 0);
    const totalVol = items.reduce((a, g) => a + Number(g.diamondsVolume || 0), 0);

    if (kpiGrid) {
      kpiGrid.replaceChildren(
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Danh mục quà đang bật' }),
          el('div', { className: 'kpi-value', text: `${enabledCount} / ${items.length}` }),
          el('div', { className: 'kpi-sub', text: 'Đồng bộ trực tiếp từ bảng gifts' }),
        ),
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Tổng lượt gửi quà' }),
          el('div', { className: 'kpi-value', text: fmtNum(totalSends) }),
          el('div', { className: 'kpi-sub', text: 'Giao dịch quà tặng thật trong phòng Live' }),
        ),
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Tổng số lượng quà' }),
          el('div', { className: 'kpi-value', text: fmtNum(totalQty) }),
          el('div', { className: 'kpi-sub', text: 'Bao gồm combo nhiều quà liên tiếp' }),
        ),
        el(
          'div',
          { className: 'kpi-card kpi-card-emerald' },
          el('div', { className: 'kpi-label', text: 'Tổng doanh lượng Kim cương' }),
          el('div', { className: 'kpi-value kpi-value-emerald', text: `${fmtNum(totalVol)} 💎` }),
          el('div', { className: 'kpi-sub', text: `Tương đương ~${fmtVnd(totalVol * 50)} quỹ Sao DJ` }),
        ),
      );
    }

    const tbody = document.getElementById('live-gifts-tbody');
    if (!tbody) return;
    if (items.length === 0) {
      tbody.replaceChildren(makeEmptyRow(8, 'Chưa có danh mục quà tặng trong cơ sở dữ liệu.'));
      return;
    }

    tbody.replaceChildren(
      ...items.map((g) => {
        const rarity = String(g.rarity || 'common').toLowerCase();
        const rarityVariant =
          rarity === 'legendary' || rarity === 'vip' || Number(g.diamonds) >= 1000
            ? 'gold'
            : rarity === 'epic'
              ? 'cyan'
              : rarity === 'rare'
                ? 'emerald'
                : 'muted';

        return el(
          'tr',
          {},
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-primary', text: `${g.emoji || '🎁'} ${g.name}` }),
              el('code', { text: g.code }),
              g.description ? el('span', { className: 'cell-secondary', text: g.description }) : null,
            ),
          ),
          el('td', {}, makeBadge(g.rarity || 'common', rarityVariant)),
          el('td', { className: 'num cell-highlight', text: `${fmtNum(g.diamonds)} 💎` }),
          el('td', { className: 'cell-secondary', text: `${g.renderType || 'standard'} · ${((Number(g.durationMs) || 0) / 1000).toFixed(1)}s` }),
          el('td', {}, g.enabled ? makeBadge('Đang bật', 'emerald') : makeBadge('Tạm tắt', 'muted')),
          el('td', { className: 'num', text: fmtNum(g.sendCount) }),
          el('td', { className: 'num', text: fmtNum(g.quantityTotal) }),
          el('td', { className: 'num cell-highlight', text: `${fmtNum(g.diamondsVolume)} 💎` }),
        );
      }),
    );
  }

  async function loadGiftsStats() {
    const data = await apiFetch('/api/v1/admin-portal/gifts-stats');
    renderGiftsStats(data.items || []);
  }

  // =========================================================================
  // TAB 8: IMMUTABLE SHA-256 AUDIT LOGS & DECREE 147 REPORT
  // =========================================================================

  function renderAuditLogs() {
    const q = (document.getElementById('audit-search')?.value || '').trim().toLowerCase();
    const actionGroup = document.getElementById('audit-action-filter')?.value || 'all';
    const filtered = [...cachedAuditEntries]
      .reverse()
      .filter((a) => {
        if (actionGroup !== 'all' && classifyAuditActionGroup(a.action) !== actionGroup) return false;
        if (!q) return true;
        const hay = `${a.adminUsername} ${a.action} ${a.targetType} ${a.targetId} ${a.reason} ${a.ipAddress} ${a.cfRay || ''}`.toLowerCase();
        return hay.includes(q);
      });

    const metaLabel = document.getElementById('audit-window-label');
    if (metaLabel) {
      const total = Number(cachedAuditMeta.totalCount || cachedAuditEntries.length);
      const startSeq = Number(cachedAuditMeta.windowStartSeqNo || 1);
      const endSeq = cachedAuditEntries.length > 0 ? startSeq + cachedAuditEntries.length - 1 : 0;
      metaLabel.textContent =
        total > 0
          ? `Cửa sổ bản ghi mới nhất: #${fmtNum(startSeq)} → #${fmtNum(endSeq)} / Tổng ${fmtNum(total)} bản ghi trên CSDL · Đang hiển thị ${fmtNum(filtered.length)} dòng khớp bộ lọc.`
          : 'Chưa có bản ghi kiểm toán nào trong cơ sở dữ liệu.';
    }

    const tbody = document.getElementById('audit-tbody');
    if (!tbody) return;
    if (filtered.length === 0) {
      tbody.replaceChildren(makeEmptyRow(8, 'Chưa có bản ghi kiểm toán nào khớp bộ lọc.'));
      return;
    }

    tbody.replaceChildren(
      ...filtered.map((a) =>
        el(
          'tr',
          {},
          el('td', { className: 'mono cell-secondary', text: `#${a.seqNo ?? ''}` }),
          el('td', { className: 'mono cell-secondary', text: formatVnDateTime(a.createdAt, true) }),
          el('td', { className: 'cell-primary', text: a.adminUsername }),
          el('td', {}, el('code', { text: a.action })),
          el('td', { className: 'mono cell-secondary', text: `${a.targetType}:${a.targetId}` }),
          el('td', { className: 'cell-wrap', text: a.reason }),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack mono' },
              el('span', { className: 'cell-secondary pii-value', text: a.ipAddress }),
              a.cfRay ? el('span', { className: 'cell-secondary', text: `Ray: ${a.cfRay}` }) : null,
            ),
          ),
          el('td', {}, el('code', { text: `${String(a.prevHash).slice(0, 8)}… → ${String(a.entryHash).slice(0, 12)}…` })),
        ),
      ),
    );
  }

  async function loadAuditLogs() {
    const data = await apiFetch('/api/v1/admin-portal/audit-logs?limit=300');
    cachedAuditEntries = data.items || [];
    cachedAuditMeta = {
      totalCount: Number(data.totalCount ?? cachedAuditEntries.length),
      windowStartSeqNo: Number(data.windowStartSeqNo ?? 1),
      limit: Number(data.limit ?? 300),
    };
    renderAuditLogs();
  }

  function exportAuditLogsJson() {
    if (!Array.isArray(cachedAuditEntries) || cachedAuditEntries.length === 0) {
      showToast('Chưa có nhật ký kiểm toán', 'Vui lòng tải tab Nhật Ký SHA-256 trước khi xuất.', 'warn');
      return;
    }
    const payload = {
      exportedAtIso: new Date().toISOString(),
      ...cachedAuditMeta,
      entries: cachedAuditEntries,
    };
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = sanitizeDownloadFilename(`dnk-audit-sha256-${formatVnYmd(nowServerMs())}.json`, 'dnk-audit-sha256.json');
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    showToast('Đã xuất bản sao chuỗi kiểm toán SHA-256 (JSON)', a.download);
  }

  // =========================================================================
  // TAB 10 (v9.0): ZERO-TRUST SOC & RED-TEAM COMMAND CENTER
  // =========================================================================

  function openRevokeAdminSessionModal(session) {
    const ipDisplay = privacyModeEnabled ? maskPiiDisplay(session.ipAddress, 'ip') : session.ipAddress;
    openActionModal({
      title: `Thu hồi phiên Admin · @${session.adminUsername}`,
      subtitle: `JTI: ${session.jtiPreview} · IP: ${ipDisplay}`,
      warning: session.isCurrent
        ? 'CẢNH BÁO: Đây là phiên bạn đang sử dụng! Thu hồi sẽ lập tức đăng xuất bạn ra khỏi màn hình Console.'
        : 'Phiên này sẽ bị thu hồi JTI vĩnh viễn trên máy chủ ngay lập tức.',
      submitLabel: 'Thu hồi phiên ngay',
      submitVariant: 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do kiểm toán bắt buộc (>= 3 ký tự)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Phát hiện thiết bị lạ hoặc kết thúc ca trực',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/security/sessions/${encodeURIComponent(session.jti)}/revoke`, {
          method: 'POST',
          body: JSON.stringify({ reason: String(values.reason || '').trim() }),
        });
        showToast('Đã thu hồi phiên quản trị', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
        if (session.isCurrent) {
          clearSessionState();
          return;
        }
        await loadSecurityCommandCenter();
      },
    });
  }

  function openPanicRevokeAllSessionsModal() {
    openActionModal({
      title: '⚡ Thu Hồi Toàn Bộ Phiên Admin (Panic Kill-Switch)',
      subtitle: 'Bắt buộc xác thực Step-Up TOTP 6 chữ số trực tiếp trên máy chủ',
      warning:
        'Hành động khẩn cấp này sẽ hủy vĩnh viễn toàn bộ token quản trị khác đang hoạt động (hoặc cả phiên hiện tại nếu chọn). Mọi thao tác được ghi vào chuỗi SHA-256 và báo Telegram.',
      submitLabel: 'Kích hoạt Panic Kill-Switch',
      submitVariant: 'danger',
      fields: [
        {
          name: 'totpCode',
          label: 'Mã TOTP 6 chữ số (Step-Up MFA đơn dụng)',
          type: 'text',
          inputClass: 'input-totp',
          inputMode: 'numeric',
          maxLength: 6,
          autocomplete: 'one-time-code',
          digitsOnly: true,
          required: true,
          minLength: 6,
          placeholder: '000000',
        },
        {
          name: 'includeSelf',
          label: 'Thu hồi luôn cả phiên tôi đang dùng (tự đăng xuất ngay)',
          type: 'checkbox',
          value: false,
        },
        {
          name: 'reason',
          label: 'Lý do khẩn cấp (bắt buộc >= 3 ký tự)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Nghi ngờ lộ thiết bị quản trị, thu hồi toàn bộ phiên đang sống',
        },
      ],
      validate: (values) => {
        const code = String(values.totpCode || '').trim();
        if (!/^\d{6}$/.test(code)) return 'Mã TOTP Step-Up phải gồm đúng 6 chữ số.';
        return null;
      },
      onSubmit: async (values) => {
        const res = await apiFetch('/api/v1/admin-portal/security/sessions/revoke-all', {
          method: 'POST',
          body: JSON.stringify({
            totpCode: String(values.totpCode || '').trim(),
            includeSelf: Boolean(values.includeSelf),
            reason: String(values.reason || '').trim(),
          }),
        });
        showToast(
          `Đã thu hồi ${fmtNum(res.revokedCount)} phiên quản trị`,
          `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`,
          'warn',
        );
        if (values.includeSelf) {
          clearSessionState();
          return;
        }
        await Promise.all([loadOverview(), loadSecurityCommandCenter()]);
      },
    });
  }

  function openConfigureLockdownModal(currentLockdown) {
    const ld = currentLockdown || cachedSocData?.lockdown || cachedOverview?.emergencyLockdown || {};
    openActionModal({
      title: '🚨 Điều Chỉnh Công Tắc Đóng Băng Khẩn Cấp (DEFCON)',
      subtitle: 'Bắt buộc xác thực Step-Up TOTP 6 chữ số · Hiệu lực tức thì toàn máy chủ',
      warning:
        'Bật các cầu chì đóng băng khi phát hiện sự cố kinh tế, tấn công xâm nhập hoặc lỗ hổng khẩn cấp. Mọi thay đổi được ghi SHA-256 và bắn cảnh báo Telegram.',
      submitLabel: 'Áp dụng trạng thái DEFCON',
      submitVariant: 'danger',
      fields: [
        {
          name: 'freezeDiamondGrants',
          label: 'Đóng băng cấp phát Kim Cương (+) toàn hệ thống',
          type: 'checkbox',
          value: Boolean(ld.freezeDiamondGrants),
          helpText: 'Chặn toàn bộ lệnh cộng Kim Cương từ cả Admin Portal lẫn API phụ (vẫn cho phép trừ Kim Cương để thu hồi bug).',
        },
        {
          name: 'freezeCashouts',
          label: 'Đóng băng duyệt chi Rút Sao DJ & Thu hồi Kim Cương 70%',
          type: 'checkbox',
          value: Boolean(ld.freezeCashouts),
          helpText: 'Chặn nút Duyệt chi trên toàn bộ hàng đợi rút tiền (vẫn cho phép Từ chối & hoàn ví).',
        },
        {
          name: 'freezeLegacyAdminWrites',
          label: 'Khóa tuyệt đối mọi lệnh ghi qua API Quản trị phụ (/api/v1/admin/*)',
          type: 'checkbox',
          value: Boolean(ld.freezeLegacyAdminWrites),
          helpText: 'Vô hiệu hóa thao tác quản trị không có TOTP MFA trên app di động/web, buộc mọi lệnh đi qua cổng Zero-Trust này.',
        },
        {
          name: 'totpCode',
          label: 'Mã TOTP 6 chữ số (Step-Up MFA đơn dụng)',
          type: 'text',
          inputClass: 'input-totp',
          inputMode: 'numeric',
          maxLength: 6,
          autocomplete: 'one-time-code',
          digitsOnly: true,
          required: true,
          minLength: 6,
          placeholder: '000000',
        },
        {
          name: 'reason',
          label: 'Lý do kích hoạt / gỡ đóng băng (bắt buộc >= 3 ký tự)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: 'Ví dụ: Kích hoạt DEFCON kiểm tra đối soát số dư bất thường...',
        },
      ],
      validate: (values) => {
        const code = String(values.totpCode || '').trim();
        if (!/^\d{6}$/.test(code)) return 'Mã TOTP Step-Up phải gồm đúng 6 chữ số.';
        return null;
      },
      onSubmit: async (values) => {
        const res = await apiFetch('/api/v1/admin-portal/security/lockdown', {
          method: 'POST',
          body: JSON.stringify({
            totpCode: String(values.totpCode || '').trim(),
            freezeDiamondGrants: Boolean(values.freezeDiamondGrants),
            freezeCashouts: Boolean(values.freezeCashouts),
            freezeLegacyAdminWrites: Boolean(values.freezeLegacyAdminWrites),
            reason: String(values.reason || '').trim(),
          }),
        });
        syncLockdownBanner(res.lockdown);
        showToast('Đã cập nhật trạng thái DEFCON thành công', `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`, 'warn');
        await Promise.all([loadOverview(), loadSecurityCommandCenter()]);
      },
    });
  }

  function renderSocScoreGaugeSvg(hostEl, score) {
    if (!hostEl) return;
    const SVG_NS = 'http://www.w3.org/2000/svg';
    const arcGeom = computeSocGaugeArc(score, 40);

    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', '0 0 96 96');
    svg.setAttribute('class', 'soc-ring-svg');
    svg.setAttribute('aria-hidden', 'true');

    const track = document.createElementNS(SVG_NS, 'circle');
    track.setAttribute('cx', '48');
    track.setAttribute('cy', '48');
    track.setAttribute('r', String(arcGeom.radius));
    track.setAttribute('class', 'soc-ring-track');

    const arc = document.createElementNS(SVG_NS, 'circle');
    arc.setAttribute('cx', '48');
    arc.setAttribute('cy', '48');
    arc.setAttribute('r', String(arcGeom.radius));
    arc.setAttribute('class', 'soc-ring-progress');
    arc.setAttribute('stroke-dasharray', String(arcGeom.circumference));
    arc.setAttribute('stroke-dashoffset', String(arcGeom.dashOffset));
    arc.setAttribute('transform', 'rotate(-90 48 48)');

    svg.appendChild(track);
    svg.appendChild(arc);
    hostEl.replaceChildren(svg);
  }

  function renderRedTeamDrillReport(report) {
    const badgeEl = document.getElementById('soc-drill-badge');
    const metaEl = document.getElementById('soc-drill-meta');
    const bannerEl = document.getElementById('soc-drill-banner');
    const wrapEl = document.getElementById('soc-drill-table-wrap');
    const tbody = document.getElementById('soc-drill-tbody');

    const probes = Array.isArray(report?.probes) ? report.probes : [];
    const passed = Number(report?.passedCount || 0);
    const total = Number(report?.totalCount || probes.length);
    const ok = Boolean(report?.overallOk);

    if (badgeEl) {
      badgeEl.textContent = ok ? `ĐẠT ${passed}/${total} ✓` : `CẢNH BÁO ${passed}/${total}`;
      badgeEl.className = `badge badge-${ok ? 'emerald' : 'amber'}`;
    }
    if (metaEl) {
      const hashPreview = report?.auditHash ? `${String(report.auditHash).slice(0, 14)}…` : '—';
      metaEl.textContent = `Diễn tập gần nhất lúc ${formatVnDateTime(report?.ranAt || nowServerMs(), true)} · Audit Hash (redteam_self_drill): ${hashPreview}`;
    }
    if (bannerEl) {
      bannerEl.hidden = false;
      bannerEl.className = `verdict-banner ${ok ? 'verdict-ok' : 'verdict-warn'}`;
      bannerEl.textContent = ok
        ? `✓ PHÁO ĐÀI VỮNG CHẮC: ${passed}/${total} kịch bản tấn công Đội Đỏ đều bị chặn trực tiếp trên runtime thực (Audit SHA-256: ${String(report?.auditHash || '').slice(0, 16)}…).`
        : `⚠ PHÁT HIỆN ${total - passed}/${total} HẠNG MỤC CẦN SIẾT CHẶT (${passed}/${total} đạt) — xem bảng chi tiết bên dưới để cấu hình bổ sung.`;
    }
    if (wrapEl) wrapEl.hidden = false;
    if (tbody) {
      if (probes.length === 0) {
        tbody.replaceChildren(makeEmptyRow(5, 'Không có kết quả diễn tập Đội Đỏ.'));
      } else {
        tbody.replaceChildren(
          ...probes.map((pr) => {
            const isBlocked = pr.verdict === 'blocked';
            return el(
              'tr',
              { className: isBlocked ? '' : 'row-alert' },
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: pr.vector }),
                  el('code', { className: 'cell-secondary', text: pr.id }),
                ),
              ),
              el('td', { className: 'mono cell-secondary', text: pr.defense }),
              el('td', {}, makeBadge(isBlocked ? 'ĐÃ CHẶN ✓' : 'CẢNH BÁO !', isBlocked ? 'emerald' : 'amber')),
              el('td', { className: 'num mono cell-secondary', text: `${Number(pr.latencyMs || 0).toFixed(1)} ms` }),
              el('td', { className: 'cell-wrap cell-secondary', text: pr.detail }),
            );
          }),
        );
      }
    }
  }

  async function runRedTeamSelfDrill() {
    if (!adminToken || isRedTeamDrillRunning) return;
    isRedTeamDrillRunning = true;
    const topBtn = document.getElementById('soc-run-redteam-drill-btn');
    const cardBtn = document.getElementById('soc-drill-card-run-btn');
    const prevTopLabel = topBtn ? topBtn.textContent : '';
    const prevCardLabel = cardBtn ? cardBtn.textContent : '';
    if (topBtn) {
      topBtn.disabled = true;
      topBtn.textContent = 'Đang diễn tập Đội Đỏ...';
    }
    if (cardBtn) {
      cardBtn.disabled = true;
      cardBtn.textContent = 'Đang chạy 8 bài Self-Probe...';
    }
    try {
      const report = await apiFetch('/api/v1/admin-portal/security/redteam-drill', {
        method: 'POST',
        body: '{}',
      });
      renderRedTeamDrillReport(report);
      showToast(
        report.overallOk
          ? `Diễn tập Đội Đỏ ĐẠT ${report.passedCount}/${report.totalCount}`
          : `Diễn tập Đội Đỏ: ${report.passedCount}/${report.totalCount} đạt`,
        `Đã ghi sổ kiểm toán SHA-256: ${String(report.auditHash || '').slice(0, 14)}…`,
        report.overallOk ? 'ok' : 'warn',
      );
      void loadSecurityCommandCenter().catch(() => undefined);
    } catch (err) {
      if (err.status !== 401 && err.code !== 'IP_PERMANENTLY_BANNED') {
        showToast('Không thể chạy Diễn tập Đội Đỏ', err.message, 'error');
      }
    } finally {
      isRedTeamDrillRunning = false;
      if (topBtn) {
        topBtn.disabled = false;
        topBtn.textContent = prevTopLabel || '⚔️ Chạy Diễn Tập Đội Đỏ';
      }
      if (cardBtn) {
        cardBtn.disabled = false;
        cardBtn.textContent = prevCardLabel || '⚔️ Chạy Diễn Tập Đội Đỏ (Live Self-Probe)';
      }
    }
  }

  function renderSecurityCommandCenter(data) {
    cachedSocData = data;
    const p = data?.posture || {};
    const ld = data?.lockdown || {};
    const matrix = Array.isArray(data?.defenseMatrix) ? data.defenseMatrix : [];
    const sessions = Array.isArray(data?.activeSessions) ? data.activeSessions : [];
    const staffs = Array.isArray(data?.staffAdmins) ? data.staffAdmins : [];

    syncLockdownBanner(ld);
    const anyArmed = Boolean(ld.freezeDiamondGrants || ld.freezeCashouts || ld.freezeLegacyAdminWrites);
    const socBadgeAlerts = Number(p.alertCount || 0) + (anyArmed ? 1 : 0);
    setNavBadge('badge-soc-alerts', socBadgeAlerts);

    const meta = formatSecurityPostureMeta(p.score, p.alertCount);
    const scoreEl = document.getElementById('soc-posture-score');
    const ringEl = document.getElementById('soc-score-ring');
    const ringSvgHost = document.getElementById('soc-score-ring-svg');
    const gradeEl = document.getElementById('soc-posture-grade');
    const progEl = document.getElementById('soc-posture-progress');
    const summaryEl = document.getElementById('soc-posture-summary');
    if (scoreEl) scoreEl.textContent = String(meta.score);
    if (ringEl) ringEl.className = meta.ringClass;
    renderSocScoreGaugeSvg(ringSvgHost, meta.score);
    if (gradeEl) {
      gradeEl.textContent = meta.grade;
      gradeEl.className = `badge badge-${meta.badgeVariant}`;
    }
    if (progEl) progEl.value = meta.score;
    if (summaryEl) {
      summaryEl.textContent = `${fmtNum(p.armedCount)}/${fmtNum(p.totalChecks)} lớp phòng thủ ĐANG ARMED · ${fmtNum(p.standbyCount)} lớp ở chế độ chờ cấu hình biến môi trường · ${fmtNum(p.alertCount)} cảnh báo đỏ.`;
    }

    const kpiGrid = document.getElementById('soc-kpi-grid');
    if (kpiGrid) {
      kpiGrid.replaceChildren(
        makeKpiCard(
          'Phiên Admin Đang Sống',
          `${fmtNum(sessions.length)} phiên`,
          'Ràng buộc mật mã IP + User-Agent',
          sessions.length > 2 ? 'amber' : 'emerald',
        ),
        makeKpiCard(
          'Chuỗi Kiểm Toán SHA-256',
          p.auditChainOk ? 'TOÀN VẸN 100%' : 'CẢNH BÁO ĐỨT',
          `${fmtNum(p.auditCheckedCount)} bản ghi đã quét từ Genesis`,
          p.auditChainOk ? 'emerald' : 'crimson',
        ),
        makeKpiCard(
          'Đăng Nhập Sai 24h',
          `${fmtNum(p.recentLoginFailures24h)} lần`,
          `${fmtNum(p.activePermanentIpBans)} IP khóa vĩnh viễn · ${fmtNum(p.activeQuarantinedIps)} IP cách ly APT`,
          Number(p.recentLoginFailures24h) > 0 ? 'amber' : 'emerald',
        ),
        makeKpiCard(
          'Sổ Cái Kép (SUM=0)',
          p.ledgerBalanced ? 'AN TOÀN' : 'LỆCH SỔ CÁI',
          p.piiVaultDedicatedKey ? 'PII Vault AES-256-GCM: Khóa riêng' : 'PII Vault: Khóa dẫn xuất dự phòng',
          p.ledgerBalanced ? 'emerald' : 'crimson',
        ),
      );
    }

    // DEFCON Lockdown 3 Tiles
    const ldMeta = document.getElementById('soc-lockdown-meta');
    if (ldMeta) {
      ldMeta.textContent = anyArmed
        ? `🚨 ĐANG KÍCH HOẠT DEFCON bởi @${ld.updatedBy || 'admin'} lúc ${formatVnDateTime(ld.updatedAt, true)} · Lý do: ${ld.reason || '—'}`
        : ld.updatedAt
          ? `Hệ thống vận hành bình thường · Cập nhật gần nhất bởi @${ld.updatedBy || 'admin'} lúc ${formatVnDateTime(ld.updatedAt, true)}`
          : 'Chưa có lệnh đóng băng khẩn cấp nào đang bật — mọi dịch vụ vận hành bình thường.';
    }

    const ldGrid = document.getElementById('soc-lockdown-grid');
    if (ldGrid) {
      const makeTile = (title, armed, desc) =>
        el(
          'div',
          { className: `lockdown-tile${armed ? ' lockdown-tile-armed' : ''}` },
          el(
            'div',
            { className: 'lockdown-tile-head' },
            el('span', { className: 'lockdown-tile-title', text: title }),
            makeBadge(armed ? 'ĐANG ĐÓNG BĂNG' : 'Bình thường', armed ? 'crimson' : 'emerald'),
          ),
          el('p', { className: 'hint', text: desc }),
        );

      ldGrid.replaceChildren(
        makeTile(
          'Cấp Phát Kim Cương (+)',
          Boolean(ld.freezeDiamondGrants),
          'Chặn tức thì mọi giao dịch cộng Kim Cương mới từ Admin trong sự cố kinh tế.',
        ),
        makeTile(
          'Duyệt Chi Rút Sao & KC',
          Boolean(ld.freezeCashouts),
          'Tạm khóa duyệt chi rút thưởng 70% & Sao DJ cho đến khi đối soát xong.',
        ),
        makeTile(
          'API Quản Trị Phụ (/admin/*)',
          Boolean(ld.freezeLegacyAdminWrites),
          'Khóa mọi thao tác ghi từ JWT di động/web không qua Zero-Trust TOTP 2FA.',
        ),
      );
    }

    // 12-Vector Red-Team Matrix
    const rtBody = document.getElementById('soc-redteam-tbody');
    if (rtBody) {
      if (matrix.length === 0) {
        rtBody.replaceChildren(makeEmptyRow(5, 'Chưa có dữ liệu ma trận phòng thủ Đội Đỏ.'));
      } else {
        rtBody.replaceChildren(
          ...matrix.map((item) => {
            const sevVariant = item.severity === 'critical' ? 'crimson' : item.severity === 'high' ? 'amber' : 'cyan';
            const stVariant = item.status === 'armed' ? 'emerald' : item.status === 'standby' ? 'amber' : 'crimson';
            const stLabel = item.status === 'armed' ? 'ARMED ✓' : item.status === 'standby' ? 'STANDBY' : 'ALERT !';
            return el(
              'tr',
              { className: item.status === 'alert' ? 'row-alert' : '' },
              el('td', { className: 'cell-primary', text: item.vector }),
              el('td', {}, makeBadge(String(item.severity || '').toUpperCase(), sevVariant)),
              el('td', { className: 'mono cell-secondary', text: item.layer }),
              el('td', {}, makeBadge(stLabel, stVariant)),
              el('td', { className: 'cell-wrap cell-secondary', text: item.detail }),
            );
          }),
        );
      }
    }

    // Active Admin Sessions Table
    const sessBody = document.getElementById('soc-sessions-tbody');
    if (sessBody) {
      if (sessions.length === 0) {
        sessBody.replaceChildren(makeEmptyRow(7, 'Chưa ghi nhận phiên quản trị nào đang hoạt động.'));
      } else {
        sessBody.replaceChildren(
          ...sessions.map((s) =>
            el(
              'tr',
              {},
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: `@${s.adminUsername}` }),
                  s.isCurrent ? makeBadge('Phiên hiện tại', 'emerald') : makeBadge('Phiên khác', 'amber'),
                ),
              ),
              el('td', {}, el('code', { text: s.jtiPreview || String(s.jti).slice(0, 12) })),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack mono' },
                  el('span', { className: 'cell-primary pii-value', text: s.ipAddress }),
                  s.cfRay ? el('span', { className: 'cell-secondary', text: `Ray: ${s.cfRay}` }) : null,
                ),
              ),
              el('td', { className: 'cell-secondary cell-wrap', text: (s.userAgent || '—').slice(0, 72) }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack mono' },
                  el('span', { className: 'cell-secondary', text: `Vào: ${formatVnDateTime(s.createdAt, true)}` }),
                  el('span', { className: 'cell-primary', text: `Cuối: ${formatVnDateTime(s.lastSeenAt, true)}` }),
                ),
              ),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(s.expiresAt, true) }),
              el(
                'td',
                {},
                el('button', {
                  type: 'button',
                  className: s.isCurrent ? 'btn btn-ghost btn-xs' : 'btn btn-danger btn-xs',
                  text: 'Thu hồi phiên',
                  onClick: () => openRevokeAdminSessionModal(s),
                }),
              ),
            ),
          ),
        );
      }
    }

    // Staff RBAC Directory
    const staffBody = document.getElementById('soc-staff-tbody');
    if (staffBody) {
      if (staffs.length === 0) {
        staffBody.replaceChildren(makeEmptyRow(6, 'Chưa có tài khoản Staff Admin.'));
      } else {
        staffBody.replaceChildren(
          ...staffs.map((st) =>
            el(
              'tr',
              {},
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: st.displayName || st.username }),
                  el('span', { className: 'mono cell-secondary', text: `@${st.username}` }),
                ),
              ),
              el('td', {}, st.isActive ? makeBadge('Đang bật', 'emerald') : makeBadge('Đã khóa', 'crimson')),
              el('td', {}, st.totpEnabled ? makeBadge('TOTP 2FA ✓', 'emerald') : makeBadge('Tắt TOTP!', 'crimson')),
              el('td', { className: 'mono cell-secondary', text: st.lastLoginAt ? formatVnDateTime(st.lastLoginAt, true) : 'Chưa đăng nhập' }),
              el('td', { className: 'mono pii-value', text: st.lastLoginIp || '—' }),
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(st.createdAt) }),
            ),
          ),
        );
      }
    }
  }

  async function loadSecurityCommandCenter() {
    const data = await apiFetch('/api/v1/admin-portal/security/command-center');
    if (data?.serverTimeMs) syncServerClock(data.serverTimeMs);
    renderSecurityCommandCenter(data);
  }

  // ---- Sliding Token Refresh, Privacy Mode, Lock Screen & Command Palette ----

  async function rotateAdminSessionToken() {
    if (!adminToken) return;
    const ttlBtn = document.getElementById('session-ttl-btn');
    if (ttlBtn) ttlBtn.disabled = true;
    try {
      const res = await apiFetch('/api/v1/admin-portal/auth/refresh', {
        method: 'POST',
        body: '{}',
      });
      if (res?.accessToken) {
        adminToken = res.accessToken;
        sessionExpiresAtMs = Number(res.expiresAt || Date.now() + Number(res.expiresIn || 3600) * 1000);
        if (res.maxSessionExpiresAt) maxSessionExpiresAtMs = Number(res.maxSessionExpiresAt);
        sessionExpiryWarned = false;
        resetIdleAutoLock();
        showToast('Đã xoay vòng Token Zero-Trust thành công', 'JTI cũ đã bị thu hồi ngay lập tức; phiên được gia hạn an toàn.');
        if (activeTab === 'security') await loadSecurityCommandCenter();
      }
    } catch (err) {
      showToast('Không thể gia hạn phiên', err.message, 'error');
    } finally {
      if (ttlBtn) ttlBtn.disabled = false;
    }
  }

  function setPrivacyMode(enabled) {
    privacyModeEnabled = Boolean(enabled);
    document.body.classList.toggle('privacy-mode', privacyModeEnabled);
    const btn = document.getElementById('privacy-mode-btn');
    if (btn) {
      btn.setAttribute('aria-pressed', privacyModeEnabled ? 'true' : 'false');
      btn.classList.toggle('btn-privacy-active', privacyModeEnabled);
      btn.textContent = privacyModeEnabled ? '🙈 Đang che PII' : '👁 Che PII';
    }
  }

  function openPrivacyLockOverlay() {
    if (!adminToken) return;
    privacyScreenLocked = true;
    closeCommandPalette();
    const overlay = document.getElementById('privacy-lock-overlay');
    if (overlay) overlay.hidden = false;
  }

  function closePrivacyLockOverlay() {
    privacyScreenLocked = false;
    const overlay = document.getElementById('privacy-lock-overlay');
    if (overlay) overlay.hidden = true;
    resetIdleAutoLock();
  }

  async function runDualAuditVerification() {
    const verifyBtn = document.getElementById('verify-chain-btn');
    const prevLabel = verifyBtn ? verifyBtn.textContent : '';
    if (verifyBtn) {
      verifyBtn.disabled = true;
      verifyBtn.textContent = 'Đang kiểm định Server + Client...';
    }
    try {
      const [serverRes, clientRes] = await Promise.all([
        apiFetch('/api/v1/admin-portal/audit-logs/verify').catch((err) => ({
          ok: false,
          checkedCount: 0,
          brokenAtId: null,
          reason: null,
          error: err?.message || 'Lỗi kết nối máy chủ',
        })),
        verifyAuditHashChain(cachedAuditEntries),
      ]);
      const combined = combineAuditVerificationVerdicts(serverRes, clientRes);
      renderAuditVerificationVerdict(combined);
      if (combined.state === 'ok') {
        showToast('Kiểm định kép SHA-256 hợp lệ', combined.summaryText);
      } else if (combined.state === 'fail') {
        showToast('CẢNH BÁO: Phát hiện sai lệch chuỗi SHA-256!', combined.summaryText, 'error');
      } else {
        showToast('Kiểm định máy chủ chưa hoàn tất', combined.server.detailText, 'warn');
      }
    } finally {
      if (verifyBtn) {
        verifyBtn.disabled = false;
        verifyBtn.textContent = prevLabel || 'Kiểm định Kép SHA-256 (Server + Client)';
      }
    }
  }

  function buildQuickCommands() {
    return [
      { label: '🛡 8. Trung Tâm SOC & Ma Trận Đội Đỏ', sub: 'Posture score 13 vector, DEFCON, phiên Admin đang sống', run: () => void switchTab('security') },
      { label: '⚔️ Chạy Diễn Tập Đội Đỏ (Live Self-Probe)', sub: 'Chạy 8 bài kiểm định mật mã & tường lửa trực tiếp, ghi sổ SHA-256', run: () => { void switchTab('security').then(() => runRedTeamSelfDrill()); } },
      { label: '🚨 Mở Công tắc Đóng băng Khẩn cấp (DEFCON)', sub: 'Yêu cầu Step-Up TOTP 6 số đơn dụng', run: () => openConfigureLockdownModal() },
      { label: '⚡ Panic Kill-Switch: Thu hồi toàn bộ phiên Admin khác', sub: 'Yêu cầu Step-Up TOTP 6 số đơn dụng', run: () => openPanicRevokeAllSessionsModal() },
      { label: '🔐 Chạy Kiểm định Kép SHA-256 (Server + Web Crypto)', sub: 'Tải đầy đủ nhật ký mới nhất rồi kiểm định toàn bảng', run: () => { void switchTab('audit').then(() => runDualAuditVerification()); } },
      { label: '🔄 Xoay vòng & Gia hạn Token Zero-Trust', sub: 'Đổi JTI mới + thu hồi JTI cũ tức thì (tối đa 8h)', run: () => void rotateAdminSessionToken() },
      { label: privacyModeEnabled ? '👁 Tắt chế độ che PII' : '🙈 Bật chế độ che mờ PII (Email, SĐT, STK, IP)', sub: 'Bảo vệ dữ liệu khi chia sẻ màn hình', run: () => setPrivacyMode(!privacyModeEnabled) },
      { label: '🔒 Khóa che màn hình ngay lập tức (Alt+L)', sub: 'Ẩn toàn bộ nội dung Console tức thì', run: () => openPrivacyLockOverlay() },
      { label: '1. Tổng quan & Phòng Live', sub: 'KPIs, Người dùng online & Thông báo 15s', run: () => void switchTab('overview') },
      { label: '2. Chấm Công & CTV PR', sub: 'Báo cáo giờ live UTC+7 & xuất CSV Excel', run: () => void switchTab('live-hours') },
      { label: '3. Thành Viên & Hồ Sơ (Chờ KYC / Ban / Kim cương)', sub: 'Tra cứu hồ sơ sâu & Force Logout', run: () => void switchTab('members') },
      { label: '4. Báo Cáo Vi Phạm & Hộp Thư Góp Ý', sub: 'Hàng đợi kiểm duyệt SLA 24h NĐ 147', run: () => void switchTab('inbox') },
      { label: '5. Duyệt Rút Sao DJ (KYC 18+)', sub: '1 Sao = 50 VNĐ', run: () => void switchTab('cashouts') },
      { label: '6. Dòng Tiền MB Bank & Chống Bug Kim Cương', sub: 'Đối soát tự động & Thu hồi 70%', run: () => void switchTab('finance') },
      { label: '7. Kinh Tế Sổ Cái & Quà Tặng Thật', sub: 'Biên lợi nhuận 15% & thống kê quà', run: () => void switchTab('economics') },
      { label: '9. Tường Lửa Chặn IP & Operation Fortress', sub: 'IP ban vĩnh viễn & Cách ly APT', run: () => void switchTab('firewall') },
      { label: '10. Nhật Ký SHA-256 & Báo Cáo NĐ 147', sub: 'Xuất JSON kiểm toán & NĐ 147', run: () => void switchTab('audit') },
    ];
  }

  function renderCommandPaletteList() {
    const listEl = document.getElementById('cmd-palette-list');
    const q = (document.getElementById('cmd-palette-input')?.value || '').trim().toLowerCase();
    if (!listEl) return;
    const items = buildQuickCommands().filter((c) => !q || `${c.label} ${c.sub}`.toLowerCase().includes(q));
    if (items.length === 0) {
      cmdPaletteSelectedIdx = 0;
      listEl.replaceChildren(el('p', { className: 'hint', text: 'Không tìm thấy lệnh phù hợp.' }));
      return;
    }
    if (cmdPaletteSelectedIdx >= items.length) cmdPaletteSelectedIdx = 0;
    if (cmdPaletteSelectedIdx < 0) cmdPaletteSelectedIdx = items.length - 1;
    listEl.replaceChildren(
      ...items.map((item, idx) =>
        el(
          'button',
          {
            type: 'button',
            className: `cmd-palette-item${idx === cmdPaletteSelectedIdx ? ' cmd-palette-item-active' : ''}`,
            onClick: () => {
              closeCommandPalette();
              item.run();
            },
          },
          el(
            'div',
            { className: 'cell-stack' },
            el('span', { className: 'cell-primary', text: item.label }),
            el('span', { className: 'cmd-palette-item-sub', text: item.sub }),
          ),
          el('span', { className: 'chip chip-muted', text: idx === cmdPaletteSelectedIdx ? '↵ Enter' : 'Chọn' }),
        ),
      ),
    );
  }

  function openCommandPalette() {
    if (!adminToken || privacyScreenLocked) return;
    cmdPaletteSelectedIdx = 0;
    const backdrop = document.getElementById('cmd-palette-backdrop');
    const input = document.getElementById('cmd-palette-input');
    if (input) input.value = '';
    renderCommandPaletteList();
    if (backdrop) backdrop.hidden = false;
    window.setTimeout(() => input?.focus(), 20);
  }

  function closeCommandPalette() {
    const backdrop = document.getElementById('cmd-palette-backdrop');
    if (backdrop) backdrop.hidden = true;
  }

  // =========================================================================
  // TAB 6 (v8.0): FINANCE WATCHDOG, MB BANK & 30% DIAMOND BUYBACK APPROVALS
  // =========================================================================

  function openReviewDiamondCashoutModal(item, decision) {
    const isApprove = decision === 'approved';
    const displayBankAcct = privacyModeEnabled
      ? maskPiiDisplay(item.bankAccountNumber, 'bank')
      : item.bankAccountNumber;
    const displayAccountHolder = privacyModeEnabled
      ? maskPiiDisplay(item.accountHolderName, 'generic')
      : item.accountHolderName;
    openActionModal({
      title: isApprove ? 'Xác nhận ĐÃ CHUYỂN KHOẢN (70%)' : 'Từ chối & Hoàn đủ 100% Kim Cương',
      subtitle: `${item.displayName} (@${item.username}) · ${fmtNum(item.diamondsGross)} 💎 -> ${fmtVnd(item.netPayoutVnd)}`,
      warning: isApprove
        ? `Xác nhận bạn đã chuyển khoản đúng ${fmtVnd(item.netPayoutVnd)} tới ${item.bankName} · STK ${displayBankAcct} (${displayAccountHolder}).`
        : `Từ chối lệnh thu hồi này sẽ HOÀN NGAY LẬP TỨC ${fmtNum(item.diamondsGross)} 💎 về lại ví của @${item.username} trong giao dịch nguyên tử.`,
      warningVariant: isApprove ? 'amber' : 'crimson',
      submitLabel: isApprove ? 'Xác nhận đã chi trả' : 'Từ chối & Hoàn Kim Cương',
      submitVariant: isApprove ? 'emerald' : 'danger',
      fields: [
        {
          name: 'reason',
          label: 'Lý do / Mã tham chiếu chuyển khoản (ghi vào sổ kiểm toán SHA-256)',
          type: 'textarea',
          required: true,
          minLength: 3,
          placeholder: isApprove
            ? 'Ví dụ: Đã CK MB Bank mã FT26340... đủ 70.000đ'
            : 'Ví dụ: Sai số tài khoản hoặc tên chủ tài khoản không khớp',
        },
      ],
      onSubmit: async (values) => {
        const res = await apiFetch(`/api/v1/admin-portal/diamond-cashouts/${encodeURIComponent(item.id)}/review`, {
          method: 'POST',
          body: JSON.stringify({ decision, reason: String(values.reason || '').trim() }),
        });
        showToast(
          isApprove ? 'Đã duyệt chi trả thu hồi Kim Cương' : 'Đã từ chối & hoàn Kim Cương',
          `Audit Hash: ${String(res.auditHash || '').slice(0, 14)}…`,
        );
        await Promise.all([loadOverview(), loadFinanceWatchdog()]);
      },
    });
  }

  function renderFinanceHoldersTable() {
    const tbody = document.getElementById('finance-holders-tbody');
    if (!tbody || !cachedFinance) return;
    const q = (document.getElementById('finance-holders-search')?.value || '').trim().toLowerCase();
    const anomalyOnly = Boolean(document.getElementById('finance-anomaly-only')?.checked);
    const list = (cachedFinance.holders || []).filter((h) => {
      if (anomalyOnly && !h.isAnomaly) return false;
      if (!q) return true;
      return `${h.username || ''} ${h.displayName || ''} ${h.userId || ''}`.toLowerCase().includes(q);
    });

    if (list.length === 0) {
      tbody.replaceChildren(
        makeEmptyRow(8, anomalyOnly ? 'Không có tài khoản bất thường nào — hệ thống an toàn.' : 'Chưa có thành viên nào giữ Kim Cương.'),
      );
      return;
    }

    tbody.replaceChildren(
      ...list.map((h) =>
        el(
          'tr',
          { className: h.isAnomaly ? 'row-alert' : '' },
          el(
            'td',
            {},
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-primary', text: h.displayName || h.username }),
              el(
                'div',
                { className: 'badge-row' },
                el('span', { className: 'cell-secondary mono', text: `@${h.username}` }),
                h.vipTier > 0 ? makeBadge(`VIP ${h.vipTier}`, 'gold') : makeBadge('Member', 'muted'),
                h.isBanned ? makeBadge('ĐÃ KHÓA', 'crimson') : null,
              ),
            ),
          ),
          el(
            'td',
            { className: 'num' },
            el(
              'div',
              { className: 'cell-stack' },
              el('span', { className: 'cell-highlight', text: `${fmtNum(h.diamonds)} 💎` }),
              el('span', { className: 'cell-secondary', text: fmtVnd(h.diamondsValueVnd) }),
            ),
          ),
          el('td', { className: 'num', text: `${fmtNum(h.totalTopup)} 💎` }),
          el('td', { className: 'num', text: `${fmtNum(h.totalGiftReceived)} 💎` }),
          el('td', { className: 'num', text: `${fmtNum(h.totalAdminGrant)} 💎` }),
          el('td', { className: 'num cell-secondary', text: `${fmtNum(h.totalSpent)} / ${fmtNum(h.totalCashedOut)}` }),
          el(
            'td',
            {},
            h.isAnomaly
              ? el(
                  'div',
                  { className: 'cell-stack' },
                  makeBadge('CẢNH BÁO BẤT THƯỜNG', 'crimson'),
                  el('span', { className: 'cell-secondary', text: h.anomalyReason || '' }),
                )
              : makeBadge('Khớp sổ cái', 'emerald'),
          ),
          el(
            'td',
            {},
            el(
              'div',
              { className: 'action-group' },
              el('button', {
                type: 'button',
                className: 'btn btn-ghost btn-xs',
                text: 'Soi hồ sơ',
                onClick: () => void openMemberDrawer(h.userId),
              }),
              el('button', {
                type: 'button',
                className: 'btn btn-gold btn-xs',
                text: '💎 Cấp/Trừ',
                onClick: () =>
                  openGrantDiamondsModal({
                    id: h.userId,
                    username: h.username,
                    displayName: h.displayName,
                    diamonds: h.diamonds,
                    isUnlimitedDiamonds: false,
                  }),
              }),
            ),
          ),
        ),
      ),
    );
  }

  function renderFinanceWatchdog() {
    const f = cachedFinance;
    if (!f) return;
    const s = f.summary || {};

    const mbChip = document.getElementById('chip-mb-status');
    if (mbChip) {
      const configured = Boolean(f.mbSyncStatus?.configured);
      const bank = f.mbSyncStatus?.bank || {};
      mbChip.textContent = configured
        ? `MB Bank ${bank.accountNumber || '030903030309'}: ĐÃ KẾT NỐI AUTO-SYNC`
        : `MB Bank ${bank.accountNumber || '030903030309'}: Chờ gắn biến SIEUTHICODE_API_URL trên Railway`;
      mbChip.className = `chip ${configured ? 'chip-emerald' : 'chip-gold'}`;
    }

    const tgChip = document.getElementById('chip-tg-status');
    if (tgChip) {
      const ok = Boolean(f.telegramConfigured);
      tgChip.textContent = ok ? 'Telegram Bot: ĐÃ KẾT NỐI BÁO SỐ DƯ' : 'Telegram Bot: Chờ gắn TELEGRAM_BOT_TOKEN & CHAT_ID';
      tgChip.className = `chip ${ok ? 'chip-emerald' : 'chip-muted'}`;
    }

    const kpiGrid = document.getElementById('finance-kpi-grid');
    if (kpiGrid) {
      kpiGrid.replaceChildren(
        el(
          'div',
          { className: 'kpi-card' },
          el('div', { className: 'kpi-label', text: 'Kim Cương đang lưu thông' }),
          el('div', { className: 'kpi-value', text: `${fmtNum(s.totalDiamondsInCirculation)} 💎` }),
          el('div', { className: 'kpi-sub', text: `Giá trị quy đổi: ${fmtVnd(s.totalCirculationVnd)} · ${fmtNum(s.totalHoldersCount)} tài khoản` }),
        ),
        el(
          'div',
          { className: 'kpi-card kpi-card-emerald' },
          el('div', { className: 'kpi-label', text: 'Tổng nạp khớp MB Bank' }),
          el('div', { className: 'kpi-value kpi-value-emerald', text: fmtVnd(s.totalBankMatchedVnd) }),
          el('div', {
            className: 'kpi-sub',
            text: `${fmtNum(s.totalBankMatchedCount)} giao dịch · Số dư Bank gần nhất: ${s.lastBankBalanceVnd !== null && s.lastBankBalanceVnd !== undefined ? fmtVnd(s.lastBankBalanceVnd) : 'Chưa đồng bộ'}`,
          }),
        ),
        el(
          'div',
          { className: `kpi-card${Number(s.pendingDiamondCashoutsCount) > 0 ? ' kpi-card-amber' : ''}` },
          el('div', { className: 'kpi-label', text: 'Lệnh thu hồi KC chờ chi (70%)' }),
          el('div', {
            className: `kpi-value${Number(s.pendingDiamondCashoutsCount) > 0 ? ' kpi-value-amber' : ''}`,
            text: `${fmtNum(s.pendingDiamondCashoutsCount)} lệnh`,
          }),
          el('div', { className: 'kpi-sub', text: `Tổng cần chuyển: ${fmtVnd(s.pendingDiamondCashoutsVnd)}` }),
        ),
        el(
          'div',
          { className: `kpi-card${Number(s.anomalyUsersCount) > 0 ? ' kpi-card-crimson' : ' kpi-card-emerald'}` },
          el('div', { className: 'kpi-label', text: 'Cảnh báo bất thường / Bug' }),
          el('div', {
            className: `kpi-value${Number(s.anomalyUsersCount) > 0 ? ' kpi-value-crimson' : ' kpi-value-emerald'}`,
            text: Number(s.anomalyUsersCount) > 0 ? `${fmtNum(s.anomalyUsersCount)} CẢNH BÁO` : 'AN TOÀN (0)',
          }),
          el('div', { className: 'kpi-sub', text: 'Đối soát tự động ví người dùng vs sổ cái kép' }),
        ),
      );
    }

    setNavBadge('badge-finance-alerts', Number(s.pendingDiamondCashoutsCount || 0) + Number(s.anomalyUsersCount || 0));

    // Cashout queue table
    const coTbody = document.getElementById('finance-cashouts-tbody');
    if (coTbody) {
      const cashouts = f.diamondCashouts || [];
      if (cashouts.length === 0) {
        coTbody.replaceChildren(makeEmptyRow(8, 'Chưa có yêu cầu thu hồi Kim Cương nào.'));
      } else {
        coTbody.replaceChildren(
          ...cashouts.map((c) => {
            const isPending = c.status === 'pending';
            const badge =
              c.status === 'approved'
                ? makeBadge('Đã chi trả', 'emerald')
                : c.status === 'rejected'
                  ? makeBadge('Đã từ chối · Hoàn KC', 'crimson')
                  : makeBadge('Chờ chuyển khoản', 'amber');
            return el(
              'tr',
              {},
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(c.createdAt, true) }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary', text: c.displayName || c.username }),
                  el('span', { className: 'cell-secondary mono', text: `@${c.username}` }),
                ),
              ),
              el('td', { className: 'num', text: `${fmtNum(c.diamondsGross)} 💎` }),
              el('td', { className: 'num cell-secondary', text: `-${fmtNum(c.feeDiamonds)} 💎 (${c.feePct}%)` }),
              el('td', { className: 'num cell-highlight', text: fmtVnd(c.netPayoutVnd) }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'cell-primary pii-value', text: `${c.bankName} · ${c.bankAccountNumber}` }),
                  el('span', { className: 'cell-secondary pii-value', text: `${c.accountHolderName}${c.userNote ? ` · "${c.userNote}"` : ''}` }),
                ),
              ),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  badge,
                  c.reviewReason ? el('span', { className: 'cell-secondary', text: c.reviewReason }) : null,
                ),
              ),
              el(
                'td',
                {},
                isPending
                  ? el(
                      'div',
                      { className: 'action-row' },
                      el('button', {
                        type: 'button',
                        className: 'btn btn-emerald btn-xs',
                        text: 'Duyệt đã CK',
                        onClick: () => openReviewDiamondCashoutModal(c, 'approved'),
                      }),
                      el('button', {
                        type: 'button',
                        className: 'btn btn-danger-outline btn-xs',
                        text: 'Từ chối & Hoàn',
                        onClick: () => openReviewDiamondCashoutModal(c, 'rejected'),
                      }),
                    )
                  : el('span', { className: 'cell-secondary', text: 'Đã xử lý' }),
              ),
            );
          }),
        );
      }
    }

    renderFinanceHoldersTable();

    // Bank transactions table
    const bankTbody = document.getElementById('finance-bank-tbody');
    if (bankTbody) {
      const txns = f.recentBankTxns || [];
      if (txns.length === 0) {
        bankTbody.replaceChildren(makeEmptyRow(8, 'Chưa ghi nhận sao kê đối soát MB Bank nào.'));
      } else {
        bankTbody.replaceChildren(
          ...txns.map((b) =>
            el(
              'tr',
              {},
              el('td', { className: 'mono cell-secondary', text: formatVnDateTime(b.createdAt, true) }),
              el('td', { className: 'mono', text: b.bankTxnId }),
              el(
                'td',
                {},
                el(
                  'div',
                  { className: 'cell-stack' },
                  el('span', { className: 'mono cell-primary', text: b.transferCode || '—' }),
                  el('span', { className: 'cell-secondary pii-value', text: b.description || '' }),
                ),
              ),
              el('td', { className: 'mono', text: b.username ? `@${b.username}` : '—' }),
              el('td', { className: 'num', text: fmtVnd(b.amountVnd) }),
              el('td', { className: 'num cell-highlight', text: `+${fmtNum(b.creditedDiamonds)} 💎` }),
              el('td', { className: 'num cell-secondary', text: b.bankBalanceVnd !== null && b.bankBalanceVnd !== undefined ? fmtVnd(b.bankBalanceVnd) : '—' }),
              el('td', {}, makeBadge(b.status === 'credited' ? 'Đã cộng ví' : b.status, b.status === 'credited' ? 'emerald' : 'amber')),
            ),
          ),
        );
      }
    }
  }

  async function loadFinanceWatchdog() {
    cachedFinance = await apiFetch('/api/v1/admin-portal/finance-watchdog');
    renderFinanceWatchdog();
  }

  // =========================================================================
  // TAB LOADER & LIVE 1s TICKER
  // =========================================================================

  async function loadTabData(tabName) {
    if (!adminToken) return;
    try {
      if (tabName === 'overview') {
        await Promise.all([loadOverview(), loadOnlineConnections(), loadLiveMonitor(), loadGlobalBroadcasts()]);
      } else if (tabName === 'live-hours') {
        await loadLiveHours();
      } else if (tabName === 'members') {
        await loadMembers(false);
      } else if (tabName === 'inbox') {
        await Promise.all([loadReports(), loadFeedback()]);
      } else if (tabName === 'cashouts') {
        await loadCashouts();
      } else if (tabName === 'finance') {
        await loadFinanceWatchdog();
      } else if (tabName === 'firewall') {
        await loadFirewall();
      } else if (tabName === 'economics') {
        await loadGiftsStats();
      } else if (tabName === 'audit') {
        await loadAuditLogs();
      } else if (tabName === 'security') {
        await loadSecurityCommandCenter();
      }
    } catch (err) {
      if (err.status !== 401 && err.code !== 'IP_PERMANENTLY_BANNED') {
        showToast('Lỗi tải dữ liệu', err.message, 'error');
      }
    }
  }

  async function refreshAllVisible(silent = false) {
    if (!adminToken || isRefreshing) return;
    isRefreshing = true;
    try {
      await loadOverview();
      if (activeTab === 'overview') {
        await Promise.all([
          loadOnlineConnections(),
          loadLiveMonitor(),
          loadGlobalBroadcasts(),
          loadSecurityCommandCenter().catch(() => undefined),
        ]);
      } else if (activeTab === 'security') {
        await loadTabData('security');
      } else {
        await Promise.all([loadTabData(activeTab), loadSecurityCommandCenter().catch(() => undefined)]);
      }
      if (!silent) showToast('Đã đồng bộ dữ liệu mới nhất', formatVnClock(nowServerMs()));
    } catch (err) {
      if (!silent && err.status !== 401 && err.code !== 'IP_PERMANENTLY_BANNED') {
        showToast('Không thể làm mới dữ liệu', err.message, 'error');
      }
    } finally {
      isRefreshing = false;
    }
  }

  function startRealtimeTimers() {
    if (tickTimerId) window.clearInterval(tickTimerId);
    if (autoRefreshTimerId) window.clearInterval(autoRefreshTimerId);

    const tick = () => {
      const clockEl = document.getElementById('topbar-clock');
      if (clockEl) clockEl.textContent = formatVnClock(nowServerMs());

      const ttlBtn = document.getElementById('session-ttl-btn');
      if (ttlBtn && sessionExpiresAtMs > 0) {
        const remSec = Math.max(0, Math.floor((sessionExpiresAtMs - Date.now()) / 1000));
        ttlBtn.textContent = remSec > 0 ? `Phiên: ${formatSessionCountdown(remSec)} · Gia hạn` : 'Phiên hết hạn · Đăng nhập lại';
        ttlBtn.classList.toggle('ttl-pill-warn', remSec > 0 && remSec <= 300);
        ttlBtn.classList.toggle('ttl-pill-expired', remSec === 0);
        if (maxSessionExpiresAtMs > 0) {
          ttlBtn.title = `Xoay vòng & gia hạn Token Zero-Trust (trần tối đa 8h đến ${formatVnDateTime(maxSessionExpiresAtMs, true)})`;
        }
        if (remSec > 0 && remSec <= 300 && !sessionExpiryWarned) {
          sessionExpiryWarned = true;
          showToast(
            'Phiên quản trị sắp hết hạn (< 5 phút)',
            'Bấm nút "Gia hạn" trên thanh trên cùng để xoay vòng Token mới mà không mất dữ liệu đang nhập.',
            'warn',
          );
        }
      }

      const nowSrv = nowServerMs();
      document.querySelectorAll('[data-live-started-at]').forEach((node) => {
        const startedAt = Number(node.dataset.liveStartedAt);
        if (Number.isFinite(startedAt) && startedAt > 0) {
          const sec = Math.max(0, Math.floor((nowSrv - startedAt) / 1000));
          node.textContent = formatDurationHms(sec);
        }
      });

      const nowClient = Date.now();
      document.querySelectorAll('[data-live-base-sec]').forEach((node) => {
        const baseSec = Number(node.dataset.liveBaseSec || 0);
        const fetchedAt = Number(node.dataset.liveFetchedAt || nowClient);
        const delta = Math.max(0, Math.floor((nowClient - fetchedAt) / 1000));
        node.textContent = formatDurationHms(baseSec + delta);
      });
    };

    tick();
    tickTimerId = window.setInterval(tick, 1000);

    autoRefreshTimerId = window.setInterval(() => {
      const enabled = document.getElementById('auto-refresh-toggle')?.checked;
      if (enabled && adminToken && !activeModalConfig) {
        void refreshAllVisible(true);
      }
    }, 30_000);
  }

  // =========================================================================
  // WIRE STATIC UI & EVENT LISTENERS
  // =========================================================================

  const apiBaseInput = document.getElementById('api-base-input');
  const apiBaseLockBadge = document.getElementById('api-base-lock-badge');
  if (apiBaseInput) {
    apiBaseInput.value = defaultApiBase;
    if (isDecoupledEdgeHost) {
      apiBaseInput.readOnly = true;
      apiBaseInput.title = 'Đã khóa cứng máy chủ API production để chống giả mạo đánh cắp mật khẩu & TOTP';
      if (apiBaseLockBadge) apiBaseLockBadge.hidden = false;
    }
  }
  renderStaticEconomicsTables();

  // Keyboard shortcuts: Ctrl+K (Command Palette), Alt+L (Privacy Lock Screen), Escape (close topmost overlay)
  // Strictly blocked while Privacy Lock Screen is active so zero actions can execute behind the lock.
  document.addEventListener('keydown', (ev) => {
    if (privacyScreenLocked) {
      if ((ev.ctrlKey || ev.metaKey) && String(ev.key || '').toLowerCase() === 'k') {
        ev.preventDefault();
      }
      return;
    }
    if (adminToken && (ev.ctrlKey || ev.metaKey) && String(ev.key || '').toLowerCase() === 'k') {
      ev.preventDefault();
      openCommandPalette();
      return;
    }
    if (adminToken && ev.altKey && String(ev.key || '').toLowerCase() === 'l') {
      ev.preventDefault();
      openPrivacyLockOverlay();
      return;
    }
    if (ev.key !== 'Escape') return;
    if (!document.getElementById('cmd-palette-backdrop')?.hidden) {
      closeCommandPalette();
    } else if (activeModalConfig) {
      closeActionModal();
    } else if (!document.getElementById('sessions-modal-backdrop')?.hidden) {
      closeSessionsModal();
    } else if (activeDrawerUserId) {
      closeMemberDrawer();
    }
  });

  // Auto-strip non-digits on TOTP input for faster clean entry
  document.getElementById('admin-totp')?.addEventListener('input', (ev) => {
    const elInput = ev.currentTarget;
    if (elInput && typeof elInput.value === 'string') {
      elInput.value = elInput.value.replace(/\D/g, '').slice(0, 6);
    }
  });

  // Login submit
  document.getElementById('admin-login-form')?.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const errBox = document.getElementById('login-error');
    const submitBtn = document.getElementById('login-submit-btn');
    if (errBox) errBox.hidden = true;

    const rawApiBase = isDecoupledEdgeHost
      ? PRODUCTION_API_ORIGIN
      : (document.getElementById('api-base-input')?.value || defaultApiBase).trim().replace(/\/+$/, '');
    const safeApiBase = validatePortalApiBase(rawApiBase);
    if (!safeApiBase) {
      if (errBox) {
        errBox.textContent =
          'Máy chủ API quản trị không nằm trong danh sách tin cậy chính thức của DNK Radio (chống giả mạo mật khẩu/TOTP).';
        errBox.hidden = false;
      }
      return;
    }
    apiBase = safeApiBase;
    if (apiBaseInput && isDecoupledEdgeHost) {
      apiBaseInput.value = safeApiBase;
    }
    const username = (document.getElementById('admin-username')?.value || '').trim();
    const password = document.getElementById('admin-password')?.value || '';
    const totpCode = (document.getElementById('admin-totp')?.value || '').trim();

    if (!username || !password || !totpCode) {
      if (errBox) {
        errBox.textContent = 'Vui lòng nhập đầy đủ tài khoản Staff Admin, mật khẩu và mã TOTP 6 chữ số.';
        errBox.hidden = false;
      }
      return;
    }

    if (submitBtn) {
      submitBtn.disabled = true;
      submitBtn.textContent = 'Đang xác thực Zero-Trust...';
    }

    try {
      const res = await fetchWithTimeout(
        `${apiBase}/api/v1/admin-portal/auth/login`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ username, password, totpCode }),
        },
        PORTAL_FETCH_TIMEOUT_MS,
      );
      const body = await res.json().catch(() => ({}));
      if (!res.ok) {
        const code = typeof body?.error?.code === 'string' ? body.error.code : '';
        const msg = sanitizeClientErrorMessage(body?.error?.message || code, 'Xác thực quản trị thất bại');
        if (res.status === 403 && code === 'IP_PERMANENTLY_BANNED') {
          triggerPermanentLockout(msg);
          return;
        }
        throw new Error(msg);
      }

      adminToken = body.accessToken;
      currentAdmin = body.admin;
      sessionExpiresAtMs = Number(body.expiresAt || Date.now() + Number(body.expiresIn || 3600) * 1000);
      maxSessionExpiresAtMs = Number(body.maxSessionExpiresAt || Date.now() + 8 * 3600 * 1000);
      sessionExpiryWarned = false;

      const sessionPill = document.getElementById('session-pill');
      if (sessionPill) {
        sessionPill.textContent = `MFA · ${currentAdmin.displayName || currentAdmin.username} (@${currentAdmin.username})`;
      }

      document.getElementById('login-panel').hidden = true;
      document.getElementById('console-main').hidden = false;
      document.getElementById('admin-password').value = '';
      document.getElementById('admin-totp').value = '';

      applyLiveHoursPreset('today');
      startRealtimeTimers();
      resetIdleAutoLock();
      await Promise.all([
        loadOverview(),
        loadOnlineConnections(),
        loadLiveMonitor(),
        loadGlobalBroadcasts(),
        loadSecurityCommandCenter().catch(() => undefined),
      ]);
      showToast('Đăng nhập Zero-Trust thành công', `Xin chào ${currentAdmin.displayName || currentAdmin.username}`);
    } catch (err) {
      if (errBox) {
        errBox.textContent = sanitizeClientErrorMessage(err?.message, 'Xác thực thất bại');
        errBox.hidden = false;
      }
    } finally {
      if (submitBtn && document.getElementById('lockout-banner')?.hidden) {
        submitBtn.disabled = false;
        submitBtn.textContent = 'Xác thực Zero-Trust & Mở Console';
      }
    }
  });

  // Topbar buttons & v9.0 SOC Executive Controls
  document.getElementById('refresh-all-btn')?.addEventListener('click', () => {
    void refreshAllVisible(false);
  });

  document.getElementById('logout-btn')?.addEventListener('click', () => {
    void serverLogoutAndClear('Token quản trị đã bị thu hồi cả trên máy chủ lẫn bộ nhớ RAM.');
  });

  document.getElementById('cmd-palette-btn')?.addEventListener('click', openCommandPalette);
  document.getElementById('cmd-palette-close')?.addEventListener('click', closeCommandPalette);
  document.getElementById('cmd-palette-backdrop')?.addEventListener('click', (ev) => {
    if (ev.target === ev.currentTarget) closeCommandPalette();
  });
  document.getElementById('cmd-palette-input')?.addEventListener('input', () => {
    cmdPaletteSelectedIdx = 0;
    renderCommandPaletteList();
  });
  document.getElementById('cmd-palette-input')?.addEventListener('keydown', (ev) => {
    if (ev.key === 'ArrowDown') {
      ev.preventDefault();
      cmdPaletteSelectedIdx += 1;
      renderCommandPaletteList();
    } else if (ev.key === 'ArrowUp') {
      ev.preventDefault();
      cmdPaletteSelectedIdx -= 1;
      renderCommandPaletteList();
    } else if (ev.key === 'Enter') {
      ev.preventDefault();
      const active =
        document.querySelector('#cmd-palette-list .cmd-palette-item-active') ||
        document.querySelector('#cmd-palette-list .cmd-palette-item');
      active?.click();
    }
  });

  document.getElementById('privacy-mode-btn')?.addEventListener('click', () => {
    setPrivacyMode(!privacyModeEnabled);
    showToast(
      privacyModeEnabled ? 'Đã bật chế độ che mờ PII' : 'Đã tắt chế độ che mờ PII',
      privacyModeEnabled ? 'Di chuột lên ô dữ liệu để soi nhanh từng trường.' : 'Hiển thị đầy đủ dữ liệu.',
    );
  });

  document.getElementById('session-ttl-btn')?.addEventListener('click', () => {
    void rotateAdminSessionToken();
  });

  document.getElementById('idle-timeout-select')?.addEventListener('change', (ev) => {
    const mins = Math.max(5, Math.min(60, Number(ev.currentTarget?.value || 15)));
    idleLockMs = mins * 60 * 1000;
    resetIdleAutoLock();
    showToast('Đã cập nhật tự khóa phiên', `Tự động thu hồi phiên sau ${mins} phút không thao tác.`);
  });

  document.getElementById('lock-screen-btn')?.addEventListener('click', openPrivacyLockOverlay);
  document.getElementById('privacy-unlock-btn')?.addEventListener('click', closePrivacyLockOverlay);
  document.getElementById('privacy-logout-btn')?.addEventListener('click', () => {
    void serverLogoutAndClear('Đã đăng xuất từ màn hình khóa bảo mật.');
  });
  document.getElementById('lockdown-banner-manage-btn')?.addEventListener('click', () => {
    switchTab('security');
  });

  // Tab 10 SOC controls
  renderSocScoreGaugeSvg(document.getElementById('soc-score-ring-svg'), 0);
  document.getElementById('soc-run-redteam-drill-btn')?.addEventListener('click', () => {
    void runRedTeamSelfDrill();
  });
  document.getElementById('soc-drill-card-run-btn')?.addEventListener('click', () => {
    void runRedTeamSelfDrill();
  });
  document.getElementById('soc-reload-btn')?.addEventListener('click', () => {
    void loadSecurityCommandCenter().then(() => showToast('Đã cập nhật dữ liệu Trung tâm SOC & Đội Đỏ'));
  });
  document.getElementById('soc-run-dual-audit-btn')?.addEventListener('click', () => {
    void switchTab('audit').then(() => runDualAuditVerification());
  });
  document.getElementById('soc-open-lockdown-btn')?.addEventListener('click', () => openConfigureLockdownModal());
  document.getElementById('soc-configure-lockdown-btn')?.addEventListener('click', () => openConfigureLockdownModal());
  document.getElementById('soc-panic-revoke-btn')?.addEventListener('click', openPanicRevokeAllSessionsModal);

  // Sidebar navigation
  document.querySelectorAll('.nav-tab').forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.getAttribute('data-tab');
      if (target) switchTab(target);
    });
  });

  // Tab 1 buttons & Global 15s Broadcast Composer
  document.getElementById('refresh-online-btn')?.addEventListener('click', () => {
    void Promise.all([loadOverview(), loadOnlineConnections()]).then(() =>
      showToast('Đã cập nhật số người đang kết nối Web App & App'),
    );
  });
  document.getElementById('refresh-live-monitor-btn')?.addEventListener('click', () => {
    void Promise.all([loadOverview(), loadOnlineConnections(), loadLiveMonitor(), loadGlobalBroadcasts()]).then(() => showToast('Đã cập nhật danh sách phòng Live'));
  });
  document.getElementById('refresh-broadcasts-btn')?.addEventListener('click', () => {
    void loadGlobalBroadcasts().then(() => showToast('Đã tải lịch sử thông báo toàn phòng live'));
  });
  const gbMsgInput = document.getElementById('gb-message');
  const gbCharCount = document.getElementById('gb-char-count');
  gbMsgInput?.addEventListener('input', () => {
    if (gbCharCount) gbCharCount.textContent = String(gbMsgInput.value.length);
  });
  document.getElementById('global-broadcast-form')?.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const message = (gbMsgInput?.value || '').trim();
    const style = document.getElementById('gb-style')?.value || 'imperial_gold';
    const durationMs = Number(document.getElementById('gb-duration')?.value || 15000);
    const btn = document.getElementById('gb-submit-btn');
    if (!message) {
      showToast('Thiếu nội dung thông báo', 'Vui lòng nhập nội dung cần phát tới toàn bộ phòng live.', 'error');
      return;
    }
    if (btn) btn.disabled = true;
    try {
      const res = await apiFetch('/api/v1/admin-portal/broadcasts/global', {
        method: 'POST',
        body: JSON.stringify({ message, style, durationMs }),
      });
      if (gbMsgInput) gbMsgInput.value = '';
      if (gbCharCount) gbCharCount.textContent = '0';
      showToast(
        'Đã phát thông báo toàn phòng Live!',
        `Hiển thị ${Math.round(durationMs / 1000)}s · Audit Hash ${String(res.auditHash).slice(0, 12)}…`,
      );
      await loadGlobalBroadcasts();
    } catch (err) {
      showToast('Không thể phát thông báo', err.message, 'error');
    } finally {
      if (btn) btn.disabled = false;
    }
  });

  // Tab 2 controls
  document.querySelectorAll('.preset-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const preset = btn.getAttribute('data-preset');
      if (preset) {
        applyLiveHoursPreset(preset);
        void loadLiveHours();
      }
    });
  });
  document.getElementById('lh-from')?.addEventListener('change', () => {
    document.querySelectorAll('.preset-btn').forEach((b) => b.classList.remove('active'));
    void loadLiveHours();
  });
  document.getElementById('lh-to')?.addEventListener('change', () => {
    document.querySelectorAll('.preset-btn').forEach((b) => b.classList.remove('active'));
    void loadLiveHours();
  });
  document.getElementById('lh-pr-only')?.addEventListener('change', () => void loadLiveHours());
  document.getElementById('lh-search')?.addEventListener('keydown', (ev) => {
    if (ev.key === 'Enter') {
      ev.preventDefault();
      void loadLiveHours();
    }
  });
  document.getElementById('lh-reload-btn')?.addEventListener('click', () => void loadLiveHours());
  document.getElementById('lh-export-csv-btn')?.addEventListener('click', exportLiveHoursCsv);

  // Tab 3 controls
  document.getElementById('members-search-btn')?.addEventListener('click', () => void loadMembers(true));
  document.getElementById('members-export-csv-btn')?.addEventListener('click', exportMembersCsv);
  document.getElementById('members-filter')?.addEventListener('change', () => void loadMembers(true));
  document.getElementById('members-sort')?.addEventListener('change', () => void loadMembers(true));
  document.getElementById('members-search')?.addEventListener('keydown', (ev) => {
    if (ev.key === 'Enter') {
      ev.preventDefault();
      void loadMembers(true);
    }
  });
  document.getElementById('members-prev-btn')?.addEventListener('click', () => {
    membersState.offset = Math.max(0, membersState.offset - membersState.limit);
    void loadMembers(false);
  });
  document.getElementById('members-next-btn')?.addEventListener('click', () => {
    if (membersState.offset + membersState.limit < membersState.total) {
      membersState.offset += membersState.limit;
      void loadMembers(false);
    }
  });

  // Tab 4 controls
  document.querySelectorAll('.subtab-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const sub = btn.getAttribute('data-subtab');
      if (sub) switchInboxSubtab(sub);
    });
  });
  document.getElementById('reports-status-filter')?.addEventListener('change', () => void loadReports());
  document.getElementById('reports-type-filter')?.addEventListener('change', () => void loadReports());
  document.getElementById('reports-reload-btn')?.addEventListener('click', () => void loadReports());
  document.getElementById('feedback-status-filter')?.addEventListener('change', () => void loadFeedback());
  document.getElementById('feedback-reload-btn')?.addEventListener('click', () => void loadFeedback());

  // Tab 5 controls
  document.getElementById('cashouts-status-filter')?.addEventListener('change', renderCashouts);
  document.getElementById('refresh-cashouts-btn')?.addEventListener('click', () => void loadCashouts());

  // Tab 6 (v8.0 Finance Watchdog) controls
  document.getElementById('finance-reload-btn')?.addEventListener('click', () => void loadFinanceWatchdog());
  document.getElementById('finance-export-csv-btn')?.addEventListener('click', exportFinanceHoldersCsv);
  document.getElementById('finance-holders-search')?.addEventListener('input', renderFinanceHoldersTable);
  document.getElementById('finance-anomaly-only')?.addEventListener('change', renderFinanceHoldersTable);
  document.getElementById('finance-sync-mb-btn')?.addEventListener('click', async () => {
    try {
      const res = await apiFetch('/api/v1/admin-portal/finance/sync-mb', { method: 'POST', body: '{}' });
      if (res.ok) {
        showToast('Đồng bộ MB Bank thành công', `Đã cộng ${res.summary?.credited ?? 0} đơn nạp mới`);
      } else {
        showToast('MB Bank Auto-Sync chưa sẵn sàng', res.error || 'Cần cấu hình SIEUTHICODE_API_URL trên Railway', 'error');
      }
      await loadFinanceWatchdog();
    } catch (err) {
      showToast('Lỗi đồng bộ MB Bank', err.message, 'error');
    }
  });
  document.getElementById('finance-test-tg-btn')?.addEventListener('click', async () => {
    try {
      const res = await apiFetch('/api/v1/admin-portal/finance/test-telegram', { method: 'POST', body: '{}' });
      if (res.ok) {
        showToast('Đã gửi tin nhắn kiểm tra tới Telegram!', 'Hãy mở Telegram để kiểm tra số dư hệ thống.');
      } else {
        showToast('Telegram Bot chưa cấu hình', res.error || 'Cần gắn TELEGRAM_BOT_TOKEN & TELEGRAM_CHAT_ID trên Railway', 'error');
      }
    } catch (err) {
      showToast('Lỗi gửi Telegram', err.message, 'error');
    }
  });

  // Tab 6 controls
  document.getElementById('firewall-reload-btn')?.addEventListener('click', () => void loadFirewall());
  document.getElementById('fortress-reload-btn')?.addEventListener('click', () => void loadFirewall());
  document.getElementById('manual-ip-ban-form')?.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const form = ev.currentTarget;
    const submitBtn = form?.querySelector('button[type="submit"]');
    const ipInput = document.getElementById('manual-ban-ip');
    const reasonInput = document.getElementById('manual-ban-reason');
    const ip = (ipInput?.value || '').trim();
    const reason = (reasonInput?.value || '').trim();
    if (ip.length < 3 || reason.length < 3) {
      showToast('Thiếu thông tin chặn IP', 'Cần nhập địa chỉ IP và lý do (tối thiểu 3 ký tự).', 'error');
      return;
    }
    if (submitBtn) submitBtn.disabled = true;
    try {
      const res = await apiFetch('/api/v1/admin-portal/ip-bans', {
        method: 'POST',
        body: JSON.stringify({ ip, reason }),
      });
      if (ipInput) ipInput.value = '';
      if (reasonInput) reasonInput.value = '';
      showToast(`Đã chặn vĩnh viễn IP ${res.ip}`, `Audit Hash: ${String(res.auditHash).slice(0, 14)}…`);
      await Promise.all([loadOverview(), loadFirewall()]);
    } catch (err) {
      showToast('Không thể chặn IP', sanitizeClientErrorMessage(err?.message, 'Không thể chặn IP'), 'error');
    } finally {
      if (submitBtn) submitBtn.disabled = false;
    }
  });

  // Tab 7 controls
  document.getElementById('gifts-reload-btn')?.addEventListener('click', () => void loadGiftsStats());

  // Tab 8 controls
  document.getElementById('audit-search')?.addEventListener('input', renderAuditLogs);
  document.getElementById('audit-action-filter')?.addEventListener('change', renderAuditLogs);
  document.getElementById('audit-reload-btn')?.addEventListener('click', () => void loadAuditLogs());
  document.getElementById('audit-export-json-btn')?.addEventListener('click', exportAuditLogsJson);

  document.getElementById('verify-chain-btn')?.addEventListener('click', () => {
    void runDualAuditVerification();
  });

  document.getElementById('export-nd147-btn')?.addEventListener('click', async () => {
    try {
      const report = await apiFetch('/api/v1/admin-portal/compliance/decree147-report');

      const summaryCard = document.getElementById('nd147-summary-card');
      const genEl = document.getElementById('nd147-generated-at');
      const grid = document.getElementById('nd147-metrics-grid');
      if (genEl) genEl.textContent = `${report.reportingDeadline || ''} · Xuất lúc ${report.generatedAtIso || ''}`;
      if (grid && report.metrics) {
        const m = report.metrics;
        grid.replaceChildren(
          el('div', { className: 'kpi-card' }, el('div', { className: 'kpi-label', text: 'Tổng tài khoản' }), el('div', { className: 'kpi-value', text: fmtNum(m.totalAccounts) })),
          el('div', { className: 'kpi-card' }, el('div', { className: 'kpi-label', text: 'Đã OTP SĐT +84' }), el('div', { className: 'kpi-value kpi-value-emerald', text: fmtNum(m.verifiedVietnamPhoneAccounts) })),
          el('div', { className: 'kpi-card' }, el('div', { className: 'kpi-label', text: '<16 có giám hộ' }), el('div', { className: 'kpi-value', text: fmtNum(m.minorsWithVerifiedGuardian) })),
          el('div', { className: 'kpi-card' }, el('div', { className: 'kpi-label', text: 'AI tự chặn vi phạm' }), el('div', { className: 'kpi-value', text: fmtNum(m.aiAutoBlockedViolations) })),
          el('div', { className: 'kpi-card' }, el('div', { className: 'kpi-label', text: 'Báo cáo đã xử lý' }), el('div', { className: 'kpi-value', text: fmtNum(m.humanResolvedReports) })),
        );
      }
      if (summaryCard) summaryCard.hidden = false;

      const blob = new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = sanitizeDownloadFilename(`bao-cao-nghi-dinh-147-${formatVnYmd(nowServerMs())}.json`, 'bao-cao-nghi-dinh-147.json');
      a.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      showToast('Đã xuất Báo cáo Nghị định 147', a.download);
    } catch (err) {
      showToast('Lỗi xuất báo cáo NĐ 147', err.message, 'error');
    }
  });
}
