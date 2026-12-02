/**
 * Pure Logic + Browser Controller for DNK Radio Standalone Zero-Trust Admin Portal
 */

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
  // Entries sorted oldest -> newest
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

// Browser bootstrap (skipped automatically when imported inside Node unit tests)
if (typeof document !== 'undefined') {
  let apiBase = 'http://localhost:8080';
  let adminToken = '';
  let cachedAuditEntries = [];

  const fmtVnd = (n) => `${Number(n).toLocaleString('vi-VN')} đ`;

  function renderStaticTables() {
    const econBody = document.getElementById('economics-tbody');
    if (econBody) {
      econBody.innerHTML = IAP_UNIT_ECONOMICS_TABLE.map((r) => {
        const e = computeRowEconomics(r.vnd, r.diamonds);
        return `<tr>
          <td><strong>${r.pkg}</strong></td>
          <td>${fmtVnd(r.vnd)}</td>
          <td>${r.diamonds.toLocaleString('vi-VN')} 💎</td>
          <td>${fmtVnd(e.djPayout)}</td>
          <td>${fmtVnd(e.net30)} (${e.pct30}%)</td>
          <td><strong>${fmtVnd(e.net15)} (${e.pct15}%)</strong></td>
        </tr>`;
      }).join('');
    }

    const giftsBody = document.getElementById('gifts-tbody');
    if (giftsBody) {
      giftsBody.innerHTML = SIGNATURE_3D_GIFTS.map(
        (g) => `<tr>
          <td><code>${g.code}</code></td>
          <td><strong>${g.name}</strong></td>
          <td>${g.diamonds.toLocaleString('vi-VN')}</td>
          <td>${g.renderer}</td>
          <td>${g.vapx}</td>
          <td>${g.budget}</td>
        </tr>`,
      ).join('');
    }
  }

  async function apiFetch(path, opts = {}) {
    const res = await fetch(`${apiBase}${path}`, {
      ...opts,
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${adminToken}`,
        ...(opts.headers || {}),
      },
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(data?.error?.message || data?.error?.code || `HTTP ${res.status}`);
    }
    return data;
  }

  async function refreshDashboard() {
    const overview = await apiFetch('/api/v1/admin-portal/overview');
    const kpiGrid = document.getElementById('kpi-grid');
    if (kpiGrid) {
      kpiGrid.innerHTML = [
        ['Người dùng đã xác thực SĐT (+84)', overview.verifiedPhoneUsers ?? 0],
        ['Phòng Live đang phát', overview.liveRooms ?? 0],
        ['Lệnh rút Sao chờ duyệt', overview.pendingCashouts ?? 0],
        ['Báo cáo vi phạm chờ xử lý', overview.pendingReports ?? 0],
        ['Sổ cái Kim cương & Sao cân bằng', overview.ledgerBalanced ? 'HỢP LỆ (SUM=0)' : 'CẢNH BÁO'],
      ]
        .map(
          ([label, val]) =>
            `<div class="kpi-box"><div>${label}</div><div class="val">${val}</div></div>`,
        )
        .join('');
    }

    // Cashouts
    const cashouts = await apiFetch('/api/v1/admin-portal/cashouts');
    const coBody = document.getElementById('cashouts-tbody');
    if (coBody) {
      coBody.innerHTML = (cashouts.items || [])
        .map(
          (c) => `<tr>
            <td><code>${c.id.slice(0, 10)}</code></td>
            <td>${c.username || c.userId}</td>
            <td>${c.kycVerified ? '✅ Đã KYC 18+' : '❌ Chưa KYC'}</td>
            <td>${Number(c.starsDebited).toLocaleString('vi-VN')} ⭐</td>
            <td><strong>${fmtVnd(c.payoutVnd)}</strong></td>
            <td>${c.bankCode} · ${c.bankAccountMasked}</td>
            <td>${c.status}</td>
            <td>${
              c.status === 'pending'
                ? `<button class="btn-primary" data-approve-co="${c.id}">Duyệt chi</button>
                   <button class="btn-danger" data-reject-co="${c.id}">Từ chối</button>`
                : (c.reviewReason || '—')
            }</td>
          </tr>`,
        )
        .join('');
    }

    // Audit Logs
    const audits = await apiFetch('/api/v1/admin-portal/audit-logs');
    cachedAuditEntries = audits.items || [];
    const auditBody = document.getElementById('audit-tbody');
    if (auditBody) {
      auditBody.innerHTML = cachedAuditEntries
        .map(
          (a) => `<tr>
            <td>${new Date(a.createdAt).toLocaleString('vi-VN')}</td>
            <td><strong>${a.adminUsername}</strong></td>
            <td><code>${a.action}</code></td>
            <td>${a.targetType}:${a.targetId}</td>
            <td>${a.reason}</td>
            <td>${a.ipAddress}</td>
            <td><code>${String(a.prevHash).slice(0, 8)}… → ${String(a.entryHash).slice(0, 12)}…</code></td>
          </tr>`,
        )
        .join('');
    }
  }

  renderStaticTables();

  // Tab switching
  document.querySelectorAll('.tab').forEach((btn) => {
    btn.addEventListener('click', () => {
      document.querySelectorAll('.tab').forEach((b) => b.classList.remove('active'));
      btn.classList.add('active');
      const target = btn.getAttribute('data-tab');
      document.querySelectorAll('.tab-pane').forEach((pane) => {
        const match = pane.id === `tab-${target}`;
        pane.hidden = !match;
        pane.classList.toggle('active', match);
      });
    });
  });

  // Login submit
  document.getElementById('admin-login-form')?.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const errBox = document.getElementById('login-error');
    if (errBox) errBox.hidden = true;
    try {
      apiBase = document.getElementById('api-base-input').value.trim().replace(/\/+$/, '');
      const username = document.getElementById('admin-username').value.trim();
      const password = document.getElementById('admin-password').value;
      const totpCode = document.getElementById('admin-totp').value.trim();

      const res = await fetch(`${apiBase}/api/v1/admin-portal/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ username, password, totpCode }),
      });
      const body = await res.json();
      if (!res.ok) {
        throw new Error(body?.error?.message || 'Xác thực thất bại');
      }
      adminToken = body.accessToken;
      document.getElementById('session-pill').textContent = `MFA Verified · ${body.admin.username}`;
      document.getElementById('login-panel').hidden = true;
      document.getElementById('console-main').hidden = false;
      await refreshDashboard();
    } catch (e) {
      if (errBox) {
        errBox.textContent = e.message;
        errBox.hidden = false;
      }
    }
  });

  // Audit chain verification button
  document.getElementById('verify-chain-btn')?.addEventListener('click', async () => {
    const verdictEl = document.getElementById('chain-verdict');
    const result = await verifyAuditHashChain(cachedAuditEntries);
    if (verdictEl) {
      verdictEl.textContent = result.valid
        ? `TOÀN VẸN TUYỆT ĐỐI: Đã kiểm tra ${result.checked} bản ghi nối chuỗi SHA-256 hợp lệ.`
        : `PHÁT HIỆN CAN THIỆP TRÁI PHÉP tại bản ghi ${result.brokenAtId}!`;
      verdictEl.className = `verdict-banner ${result.valid ? 'verdict-ok' : 'verdict-fail'}`;
    }
  });

  // Decree 147 Annual Report Export
  document.getElementById('export-nd147-btn')?.addEventListener('click', async () => {
    const report = await apiFetch('/api/v1/admin-portal/compliance/decree147-report');
    const blob = new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `bao-cao-nghi-dinh-147-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
  });
}
