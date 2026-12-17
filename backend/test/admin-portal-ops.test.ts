/**
 * v7.9 Zero-Trust Admin Control Plane End-to-End Tests
 *
 * Covers:
 *  - Persistent 5-failures-in-5-minutes -> permanent IP ban firewall (API + HTML) + unban recovery
 *  - Live Operations Monitor & Emergency Room Force-Stop
 *  - Live Hours Attendance & Launch PR Host Payroll calculation (UTC+7 day bounds)
 *  - Full Member Directory & Deep Member Inspector (createdAt, diamonds grant, ban/unban)
 *  - Reports & User Feedback Inbox resolution + user notification
 *  - Real Gift Telemetry + SHA-256 hash-chain integrity across all audit entries
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { verifyAuditHashChain } from '../../apps/admin-portal/src/portal-app.js';
import { nowMs } from '../src/lib/clock.ts';
import { uuid } from '../src/lib/ids.ts';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';
const ADMIN_PW = 'ThuyDuy-V79-Test-Password!';

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      ADMIN_THUYDUY_PASSWORD: ADMIN_PW,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
      JWT_ADMIN_PORTAL_SECRET: 'test-v79-admin-portal-jwt-secret-0123456789abcdef',
      DECREE147_ENFORCE: 'false',
    },
  });
});

after(async () => {
  await server.close();
});

async function portalLogin(ip: string, overrides?: { username?: string; password?: string; totpCode?: string }) {
  return server.api('POST', '/api/v1/admin-portal/auth/login', {
    headers: { 'x-forwarded-for': ip },
    body: {
      username: overrides?.username ?? 'thuyduy',
      password: overrides?.password ?? ADMIN_PW,
      totpCode: overrides?.totpCode ?? generateNodeTotp(TOTP_SECRET),
    },
  });
}

test('5 wrong admin logins within 5 minutes permanently ban IP across API & HTML until unbanned', async () => {
  const attackerIp = '203.0.113.77';
  const adminIp = '198.51.100.10';

  // Attempts 1..4 -> 401 UNAUTHORIZED
  for (let i = 1; i <= 4; i++) {
    const r = await portalLogin(attackerIp, { password: `wrong-pass-${i}` });
    assert.equal(r.status, 401, `attempt #${i} should be 401`);
  }

  // Attempt 5 -> immediately permanently banned (403 IP_PERMANENTLY_BANNED)
  const fifth = await portalLogin(attackerIp, { password: 'wrong-pass-5' });
  assert.equal(fifth.status, 403);
  assert.equal((fifth.body as { error?: { code?: string } })?.error?.code, 'IP_PERMANENTLY_BANNED');

  // Attempt 6 even with VALID password + VALID TOTP from that IP -> STILL 403!
  const sixthValid = await portalLogin(attackerIp);
  assert.equal(sixthValid.status, 403);
  assert.equal((sixthValid.body as { error?: { code?: string } })?.error?.code, 'IP_PERMANENTLY_BANNED');

  // Even loading /admin-portal/ HTML from the banned IP -> 403!
  const htmlBlocked = await fetch(`${server.baseUrl}/admin-portal/`, {
    headers: { 'x-forwarded-for': attackerIp },
  });
  assert.equal(htmlBlocked.status, 403);

  // Legitimate admin IP loads /admin-portal/ HTML cleanly with strict headers
  const htmlOk = await fetch(`${server.baseUrl}/admin-portal/`, {
    headers: { 'x-forwarded-for': adminIp },
  });
  assert.equal(htmlOk.status, 200);
  assert.equal(htmlOk.headers.get('x-frame-options'), 'DENY');
  assert.match(htmlOk.headers.get('x-robots-tag') ?? '', /noindex/i);

  // Legitimate admin logs in, views IP bans, unbans attackerIp
  const session = expectOk(await portalLogin(adminIp), 'legit admin login');
  const banList = expectOk(
    await server.api('GET', '/api/v1/admin-portal/ip-bans', {
      token: session.accessToken,
      headers: { 'x-forwarded-for': adminIp },
    }),
    'list ip bans',
  );
  assert.ok(banList.bans.some((b: { ip: string; isActive: boolean }) => b.ip === attackerIp && b.isActive));
  assert.equal(banList.policy.maxFailures, 5);
  assert.equal(banList.policy.windowMinutes, 5);

  // Manual ban another suspicious IP
  const manualIp = '203.0.113.99';
  expectOk(
    await server.api('POST', '/api/v1/admin-portal/ip-bans', {
      token: session.accessToken,
      headers: { 'x-forwarded-for': adminIp },
      body: { ip: manualIp, reason: 'Phát hiện bot dò quét cổng quản trị' },
    }),
    'manual ban ip',
  );
  const blockedManual = await portalLogin(manualIp);
  assert.equal(blockedManual.status, 403);

  // Unban attackerIp -> can log in again cleanly
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/ip-bans/${encodeURIComponent(attackerIp)}/unban`, {
      token: session.accessToken,
      headers: { 'x-forwarded-for': adminIp },
      body: { reason: 'Xác minh là IP nhân viên nhập nhầm mật khẩu' },
    }),
    'unban ip',
  );
  const recovered = expectOk(await portalLogin(attackerIp), 'recovered ip login');
  assert.ok(recovered.accessToken);
});

test('Live Hours PR Payroll, Live Monitor Force-Stop, Member Deep Inspector, Reports & Feedback Inbox, and Audit Chain', async () => {
  const adminIp = '198.51.100.20';
  const session = expectOk(await portalLogin(adminIp), 'admin login');
  const authHeaders = { 'x-forwarded-for': adminIp };

  // Create real app users: 1 PR host, 1 regular host, 1 listener/reporter
  const prHost = await server.devLogin(uniqueEmail('prhost'), { displayName: 'MC Linh Khai Trương' });
  const regularHost = await server.devLogin(uniqueEmail('reghost'), { displayName: 'DJ Minh' });
  const listener = await server.devLogin(uniqueEmail('listener'), { displayName: 'Thính Giả A' });

  const now = nowMs();
  const VN_OFFSET_MS = 7 * 3600_000;
  const vnTodayStartMs = Math.floor((now + VN_OFFSET_MS) / 86_400_000) * 86_400_000 - VN_OFFSET_MS;
  const nearVnMidnight = now - vnTodayStartMs < 185 * 60_000;
  const vnDateStr = (ts: number) => new Date(ts + VN_OFFSET_MS).toISOString().slice(0, 10);
  const targetHoursDaily = nearVnMidnight
    ? Number(Math.max(0.0001, ((now - vnTodayStartMs) / 3_600_000) * 0.5).toFixed(4))
    : 2.0;

  // 1. Designate prHost as CTV PR Khai Trương at 150,000 VND/hour, 2h/day target (scaled cleanly near 00:00-03:05 UTC+7)
  expectOk(
    await server.api('PUT', `/api/v1/admin-portal/pr-hosts/${prHost.user.id}`, {
      token: session.accessToken,
      headers: authHeaders,
      body: {
        isActive: true,
        tierLabel: 'CTV PR Khai Trương Ca Tối',
        hourlyRateVnd: 150_000,
        targetHoursDaily,
        notes: 'Hợp đồng PR tuần lễ khai trương',
        reason: 'Bổ sung CTV PR live theo giờ đợt khai trương',
      },
    }),
    'upsert pr host',
  );

  // Seed realistic rooms today:
  //  - prHost: 1 ended session (90 min = 5400s) + 1 currently LIVE session (started 45 min = 2700s ago) => total ~8100s (2.25h)
  //  - regularHost: 1 ended session (30 min = 1800s)
  const endedRoomId = uuid();
  const liveRoomId = uuid();
  const regRoomId = uuid();
  const db = server.runtime.db;

  await db.run(
    `INSERT INTO rooms (id, dj_id, title, topic, status, peak_listeners, gift_diamond_total, started_at, ended_at, end_reason, created_at)
     VALUES (?, ?, ?, ?, 'ended', 42, 1200, ?, ?, 'dj_ended', ?)`,
    [endedRoomId, prHost.user.id, 'Ca 1: Giao lưu khai trương', 'Tâm sự', now - 180 * 60_000, now - 90 * 60_000, now - 180 * 60_000],
  );
  await db.run(
    `INSERT INTO rooms (id, dj_id, title, topic, status, peak_listeners, gift_diamond_total, started_at, ended_at, dj_heartbeat_at, created_at)
     VALUES (?, ?, ?, ?, 'live', 65, 2500, ?, NULL, ?, ?)`,
    [liveRoomId, prHost.user.id, 'Ca 2: Acoustic Đêm Khai Trương', 'Acoustic', now - 45 * 60_000, now, now - 45 * 60_000],
  );
  await db.run(
    `INSERT INTO rooms (id, dj_id, title, topic, status, peak_listeners, gift_diamond_total, started_at, ended_at, end_reason, created_at)
     VALUES (?, ?, ?, ?, 'ended', 12, 50, ?, ?, 'dj_ended', ?)`,
    [regRoomId, regularHost.user.id, 'Nhạc chill cuối tuần', 'Chill', now - 60 * 60_000, now - 30 * 60_000, now - 60 * 60_000],
  );

  // 2. Verify Live Hours & PR Payroll Report (include yesterday when running between 00:00 and 03:05 UTC+7)
  const rangeQs = nearVnMidnight ? `from=${vnDateStr(now - 86_400_000)}&to=${vnDateStr(now)}` : '';
  const hoursAll = expectOk(
    await server.api('GET', `/api/v1/admin-portal/live-hours${rangeQs ? `?${rangeQs}` : ''}`, {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'live hours all',
  );
  assert.ok(hoursAll.hosts.length >= 2);
  const prEntry = hoursAll.hosts.find((h: { userId: string }) => h.userId === prHost.user.id);
  assert.ok(prEntry, 'PR host present in live-hours report');
  assert.equal(prEntry.isPrHost, true);
  assert.equal(prEntry.isLiveNow, true);
  assert.equal(prEntry.sessionsCount, 2);
  assert.ok(prEntry.rangeLiveSeconds >= 8000 && prEntry.rangeLiveSeconds <= 8200, `got ${prEntry.rangeLiveSeconds}s`);
  assert.equal(prEntry.targetMetToday, true);
  assert.ok(prEntry.estimatedPayVnd >= 335_000 && prEntry.estimatedPayVnd <= 345_000, `got ${prEntry.estimatedPayVnd} VND`);
  assert.equal(prEntry.sessions.length, 2);

  // Filter PR-only
  const hoursPrOnly = expectOk(
    await server.api('GET', `/api/v1/admin-portal/live-hours?prOnly=true${rangeQs ? `&${rangeQs}` : ''}`, {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'live hours prOnly',
  );
  assert.equal(hoursPrOnly.hosts.length, 1);
  assert.equal(hoursPrOnly.hosts[0].userId, prHost.user.id);

  // 3. Live Monitor & Emergency Room Force Stop
  const monitor = expectOk(
    await server.api('GET', '/api/v1/admin-portal/live-monitor', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'live monitor',
  );
  assert.ok(monitor.activeRooms.some((r: { id: string }) => r.id === liveRoomId));

  expectOk(
    await server.api('POST', `/api/v1/admin-portal/rooms/${liveRoomId}/force-stop`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { reason: 'Kiểm thử dừng phòng khẩn cấp từ bảng điều khiển admin' },
    }),
    'force stop room',
  );
  const monitorAfter = expectOk(
    await server.api('GET', '/api/v1/admin-portal/live-monitor', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'live monitor after stop',
  );
  assert.ok(!monitorAfter.activeRooms.some((r: { id: string }) => r.id === liveRoomId));

  // 4. Members Directory, Deep Inspector, Atomic Diamond Grant, Ban & Unban
  const members = expectOk(
    await server.api('GET', `/api/v1/admin-portal/members?q=${encodeURIComponent(prHost.user.username)}`, {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'list members',
  );
  assert.equal(members.items.length, 1);
  assert.equal(members.items[0].id, prHost.user.id);
  assert.ok(members.items[0].createdAt > 0, 'member createdAt must be populated');
  assert.equal(members.items[0].isPrHost, true);

  const grantRes = expectOk(
    await server.api('POST', `/api/v1/admin-portal/members/${prHost.user.id}/diamonds`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { amount: 500, reason: 'Thưởng khai trương CTV PR đạt KPI ngày' },
    }),
    'grant diamonds',
  );
  assert.equal(grantRes.balance, 500);

  // Ledger must remain strictly balanced (SUM = 0)
  const overview = expectOk(
    await server.api('GET', '/api/v1/admin-portal/overview', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'overview after grant',
  );
  assert.equal(overview.ledgerBalanced, true);
  assert.ok(overview.totalUsers >= 5);

  expectOk(
    await server.api('POST', `/api/v1/admin-portal/members/${regularHost.user.id}/ban`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { reason: 'Kiểm thử khóa tài khoản 3 ngày', permanent: false, days: 3 },
    }),
    'ban member',
  );
  const detailBanned = expectOk(
    await server.api('GET', `/api/v1/admin-portal/members/${regularHost.user.id}`, {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'member detail banned',
  );
  assert.equal(detailBanned.member.isBanned, true);

  expectOk(
    await server.api('POST', `/api/v1/admin-portal/members/${regularHost.user.id}/unban`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { reason: 'Mở khóa sau khi kiểm tra xong' },
    }),
    'unban member',
  );

  // 5. Reports & User Feedback Inbox
  const createdReport = expectOk(
    await server.api('POST', '/api/v1/reports', {
      token: listener.accessToken,
      body: {
        targetType: 'user',
        targetId: regularHost.user.id,
        reason: 'spam',
        description: 'Gửi link quảng cáo trong phòng live',
      },
    }),
    'create user report',
  );
  expectOk(
    await server.api('POST', '/api/v1/feedback', {
      token: listener.accessToken,
      body: {
        subject: 'Góp ý thêm khung giờ Acoustic đêm',
        content: 'Mong app mở thêm sự kiện Acoustic lúc 22h cho hội đêm khuya ạ!',
        contact: '0901234567',
      },
    }),
    'create user feedback',
  );

  const reportsInbox = expectOk(
    await server.api('GET', '/api/v1/admin-portal/reports?status=pending', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'list reports',
  );
  assert.ok(reportsInbox.items.some((r: { id: string }) => r.id === createdReport.report.id));

  expectOk(
    await server.api('POST', `/api/v1/admin-portal/reports/${createdReport.report.id}/resolve`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { status: 'resolved', action: 'warn', reason: 'Đã gửi cảnh cáo nhắc nhở lần đầu' },
    }),
    'resolve report',
  );

  const fbInbox = expectOk(
    await server.api('GET', '/api/v1/admin-portal/feedback?status=open', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'list feedback',
  );
  assert.ok(fbInbox.items.length >= 1);
  const fbId = fbInbox.items[0].id;
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/feedback/${fbId}/status`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { status: 'resolved', adminNote: 'Cảm ơn bạn! Team sẽ mở lịch Acoustic 22h cuối tuần này.', notifyUser: true },
    }),
    'resolve feedback with notification',
  );

  // 6. Real Gift Telemetry + Full Cryptographic Audit Chain Verification
  const giftStats = expectOk(
    await server.api('GET', '/api/v1/admin-portal/gifts-stats', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'gift stats',
  );
  assert.ok(giftStats.items.some((g: { code: string; diamonds: number }) => g.code === 'gift_campfire_meteor_vip' && g.diamonds === 1000));

  const audits = expectOk(
    await server.api('GET', '/api/v1/admin-portal/audit-logs', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'audit logs',
  );
  assert.ok(audits.items.length >= 8);
  const chain = await verifyAuditHashChain(audits.items);
  assert.equal(chain.valid, true, `Audit hash chain broken at ${chain.brokenAtId}`);
});

test('Reports for rooms & posts trigger admin notifications, rich previews, and 1-click interventions', async () => {
  const adminIp = '198.51.100.30';
  const session = expectOk(await portalLogin(adminIp), 'admin login');
  const authHeaders = { 'x-forwarded-for': adminIp };

  const djViolator = await server.devLogin(uniqueEmail('rep_dj'), { displayName: 'DJ Violator' });
  const postAuthor = await server.devLogin(uniqueEmail('rep_author'), { displayName: 'Post Author' });
  const reporter = await server.devLogin(uniqueEmail('rep_user'), { displayName: 'Reporter User' });

  const liveRoom = expectOk<{ id: string }>(
    await server.api('POST', '/api/v1/rooms', {
      token: djViolator.accessToken,
      body: { title: 'Phòng vi phạm nội quy 1-click', topic: 'Tâm sự' },
    }),
    'create reported room',
  );
  const badPost = expectOk<{ id?: string; post?: { id: string } }>(
    await server.api('POST', '/api/v1/posts', {
      token: postAuthor.accessToken,
      body: { content: 'Bài viết quảng cáo spam cần xóa ngay lập tức', visibility: 'public' },
    }),
    'create reported post',
  );
  const badPostId = badPost.post?.id ?? badPost.id!;

  // Report both room and post
  const rRoom = expectOk<{ report: { id: string } }>(
    await server.api('POST', '/api/v1/reports', {
      token: reporter.accessToken,
      body: { targetType: 'room', targetId: liveRoom.id, reason: 'abuse', description: 'Phát âm thanh kích động' },
    }),
    'report room',
  );
  const rPost = expectOk<{ report: { id: string } }>(
    await server.api('POST', '/api/v1/reports', {
      token: reporter.accessToken,
      body: { targetType: 'post', targetId: badPostId, reason: 'spam', description: 'Link spam quảng cáo' },
    }),
    'report post',
  );
  const rUser = expectOk<{ report: { id: string } }>(
    await server.api('POST', '/api/v1/reports', {
      token: reporter.accessToken,
      body: { targetType: 'user', targetId: djViolator.user.id, reason: 'scam', description: 'Tài khoản lừa đảo' },
    }),
    'report user',
  );

  // Admin portal queue must return pendingCount and structured room/post previews
  const queue = expectOk<{
    pendingCount: number;
    items: Array<{
      id: string;
      targetType: string;
      targetPreview?: { kind?: string; isLive?: boolean; title?: string; excerpt?: string; deleted?: boolean; ownerId?: string };
    }>;
  }>(
    await server.api('GET', '/api/v1/admin-portal/reports?status=pending', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'list pending reports with preview',
  );
  assert.ok(queue.pendingCount >= 3);
  const roomRep = queue.items.find((x) => x.id === rRoom.report.id);
  assert.equal(roomRep?.targetPreview?.kind, 'room');
  assert.equal(roomRep?.targetPreview?.isLive, true);
  assert.equal(roomRep?.targetPreview?.title, 'Phòng vi phạm nội quy 1-click');
  assert.equal(roomRep?.targetPreview?.ownerId, djViolator.user.id);

  const postRep = queue.items.find((x) => x.id === rPost.report.id);
  assert.equal(postRep?.targetPreview?.kind, 'post');
  assert.equal(postRep?.targetPreview?.deleted, false);
  assert.match(postRep?.targetPreview?.excerpt ?? '', /Bài viết quảng cáo spam/);
  assert.equal(postRep?.targetPreview?.ownerId, postAuthor.user.id);

  // 1-click stop_room intervention stops live room
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/reports/${rRoom.report.id}/resolve`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { status: 'resolved', action: 'stop_room', reason: 'Dừng phòng Live vi phạm từ hàng đợi báo cáo (1-click)' },
    }),
    '1-click stop_room',
  );
  const roomRow = await server.runtime.db.one<{ status: string }>('SELECT status FROM rooms WHERE id = ?', [liveRoom.id]);
  assert.equal(roomRow?.status, 'ended');

  // 1-click delete_post intervention soft-deletes post
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/reports/${rPost.report.id}/resolve`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { status: 'resolved', action: 'delete_post', reason: 'Xóa bài viết vi phạm từ hàng đợi báo cáo (1-click)' },
    }),
    '1-click delete_post',
  );
  const postRow = await server.runtime.db.one<{ deleted: number }>('SELECT deleted FROM posts WHERE id = ?', [badPostId]);
  assert.equal(Number(postRow?.deleted), 1);

  // 1-click ban_user intervention bans user & severs tokens
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/reports/${rUser.report.id}/resolve`, {
      token: session.accessToken,
      headers: authHeaders,
      body: { status: 'resolved', action: 'ban_user', reason: 'Khóa tài khoản vi phạm từ hàng đợi báo cáo (1-click)' },
    }),
    '1-click ban_user',
  );
  const userRow = await server.runtime.db.one<{ is_banned: number }>('SELECT is_banned FROM users WHERE id = ?', [
    djViolator.user.id,
  ]);
  assert.equal(Number(userRow?.is_banned), 1);

  const afterQueue = expectOk<{ pendingCount: number }>(
    await server.api('GET', '/api/v1/admin-portal/reports?status=pending', {
      token: session.accessToken,
      headers: authHeaders,
    }),
    'pending count zero after 1-click interventions',
  );
  assert.equal(afterQueue.pendingCount, 0);
});
