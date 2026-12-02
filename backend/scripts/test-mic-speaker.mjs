/**
 * Two-account live-room test harness for mic / speaker / gift verification.
 *
 * This drives the REAL public API with the two seeded superadmin accounts and
 * verifies everything that can be checked without a human ear:
 *
 *   * both admins authenticate;
 *   * a room can be created by one and joined by the other;
 *   * the RTC mesh reports both peers, so a WebRTC path is possible;
 *   * ICE/TURN credentials are served (required for different networks);
 *   * a gift can be sent and the realtime banner/leaderboard/event all arrive;
 *   * room background music can be set and reaches the other client.
 *
 * What it CANNOT check: whether audio is actually audible, whether the mic is
 * clean, and the real latency. Those need two physical devices — this script
 * gets the room and the data path ready, then prints the exact steps for the
 * human test.
 *
 * Run:  node scripts/test-mic-speaker.mjs
 */
import { io } from 'socket.io-client';

const BASE = process.env.DNK_BASE ?? 'https://app.dnkradio.workers.dev';

const ADMINS = [
  { username: 'thuyduy', password: 'Dnk@ThuyDuy2026' },
  { username: 'chubosua', password: 'Dnk@ChuBoSua2026' },
];

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ' — ' + detail : ''}`);
}

async function api(method, path, token, body) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      'content-type': 'application/json',
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = { raw: text };
  }
  return { status: res.status, body: json };
}

function connect(token) {
  return new Promise((resolve, reject) => {
    const s = io(BASE, {
      path: '/rt',
      transports: ['websocket'],
      reconnection: false,
      forceNew: true,
      auth: { token },
    });
    const timer = setTimeout(() => reject(new Error('session:ready timeout')), 20000);
    s.on('session:ready', () => {
      clearTimeout(timer);
      resolve(s);
    });
    s.on('connect_error', reject);
  });
}

function waitEvent(socket, event, timeoutMs = 20000) {
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      resolve(null);
    }, timeoutMs);
    const handler = (p) => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(p);
    };
    socket.on(event, handler);
  });
}

function emitAck(socket, event, payload, timeoutMs = 15000) {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(null), timeoutMs);
    socket.emit(event, payload, (res) => {
      clearTimeout(timer);
      resolve(res);
    });
  });
}

async function main() {
  console.log(`\n=== DNK Radio — bài test mic / loa / quà ===`);
  console.log(`Server: ${BASE}\n`);

  // ---------------------------------------------------------------- 1. logins
  const sessions = [];
  for (const acc of ADMINS) {
    const r = await api('POST', '/api/v1/auth/admin/login', null, {
      username: acc.username,
      password: acc.password,
      deviceId: `mic-test-${acc.username}-${Date.now()}`,
      platform: 'web',
      appVersion: '3.5.0',
    });
    const ok = r.status === 200 && Boolean(r.body?.accessToken);
    check(`đăng nhập ${acc.username}`, ok, ok ? `role=${r.body.user.role}` : `status=${r.status}`);
    if (ok) sessions.push({ ...acc, ...r.body });
  }
  if (sessions.length < 2) {
    console.log('\nKhông đủ 2 tài khoản — dừng.');
    process.exit(1);
  }

  const [a, b] = sessions;

  // ---------------------------------------------------------------- 2. ICE
  const ice = await api('GET', '/api/v1/rtc/ice', a.accessToken);
  const provider = ice.body?.provider ?? '?';
  const servers = ice.body?.iceServers ?? [];
  const hasTurn = servers.some((s) => String(s.urls).includes('turn'));
  check('ICE/TURN cho phép gọi khác mạng', hasTurn, `provider=${provider}, ${servers.length} server`);
  if (!hasTurn) {
    console.log('  ⚠️  Không có TURN → hai máy khác wifi sẽ KHÔNG nghe được nhau.');
  }

  // ---------------------------------------------------------------- 3. sockets
  const sa = await connect(a.accessToken);
  const sb = await connect(b.accessToken);
  check('2 socket realtime đã kết nối', true);

  // ---------------------------------------------------------------- 4. room
  const created = await api('POST', '/api/v1/rooms', a.accessToken, {
    title: `Test mic-loa ${new Date().toLocaleTimeString('vi-VN')}`,
    topic: 'micro và loa',
    maxListeners: 50,
  });
  const room = created.body;
  check('tạo phòng live', created.status === 200 && Boolean(room?.id), room?.id ?? '');
  if (!room?.id) process.exit(1);

  console.log(`\n  ► MÃ PHÒNG: ${room.id}`);
  console.log(`  ► DJ: ${a.username}  |  Người nghe: ${b.username}\n`);

  // ---------------------------------------------------------------- 5. join + mesh
  const snapA = waitEvent(sa, 'room:snapshot');
  sa.emit('room:join', { roomId: room.id });
  const snapAVal = await snapA;
  check('DJ vào phòng', Boolean(snapAVal?.room?.id === room.id));

  const peersAtB = waitEvent(sb, 'rtc:peers', 15000);
  const peersAtA = waitEvent(sa, 'rtc:peers', 15000);
  const snapB = waitEvent(sb, 'room:snapshot');
  sb.emit('room:join', { roomId: room.id });
  const snapBVal = await snapB;
  check('người thứ 2 vào phòng', Boolean(snapBVal?.room?.id === room.id));

  const peersB = await peersAtB;
  const peersA = await peersAtA;
  const meshA = peersA?.peers?.map((p) => p.userId) ?? [];
  const meshB = peersB?.peers?.map((p) => p.userId) ?? [];
  check(
    'mesh RTC thấy cả 2 bên',
    meshA.includes(b.user.id) && meshB.includes(a.user.id),
    `A thấy ${meshA.length} peer, B thấy ${meshB.length} peer`,
  );

  // ---------------------------------------------------------------- 6. seat + mic
  // Put B on a seat: that is the path a guest's microphone takes.
  const seatReq = await api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, b.accessToken);
  check('người 2 xin lên ghế', seatReq.status === 200, `status=${seatReq.status}`);
  const accept = await api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, a.accessToken, {
    userId: b.user.id,
  });
  check('DJ duyệt ghế', accept.status === 200, `status=${accept.status}`);
  const micOn = await api('POST', `/api/v1/rooms/${room.id}/seats/0/mic`, b.accessToken, {
    muted: false,
  });
  check('bật mic trên ghế', micOn.status === 200, `status=${micOn.status}`);

  // The guest announces its mic state over the socket; the server fans out peers.
  const micPeers = waitEvent(sa, 'rtc:peers', 10000);
  sa.emit('rtc:announce', { roomId: room.id, micOn: true });
  sb.emit('rtc:announce', { roomId: room.id, micOn: true });
  const mp = await micPeers;
  const micFlags = mp?.peers?.filter((p) => p.micOn)?.length ?? 0;
  check('server báo có người đang bật mic', micFlags >= 1, `${micFlags} peer micOn`);

  // ---------------------------------------------------------------- 7. gift
  const giftEvent = waitEvent(sa, 'gift:event');
  const giftBanner = waitEvent(sa, 'room:gift_banner');
  const sent = await api('POST', `/api/v1/rooms/${room.id}/gifts`, b.accessToken, {
    giftCode: 'xoayoc',
    receiverId: a.user.id,
    count: 1,
  });
  check(
    'gửi quà 3D legendary (xoayoc)',
    sent.status === 200,
    `status=${sent.status} ${JSON.stringify(sent.body?.error ?? '').slice(0, 80)}`,
  );
  const ge = await giftEvent;
  check('DJ nhận gift:event (hiệu ứng sẽ phát)', ge?.gift?.code === 'xoayoc');
  const gb = await giftBanner;
  check('DJ nhận banner quà', gb?.giftCode === 'xoayoc');
  if (sent.body?.unlimited) {
    check('admin có kim cương vô hạn', true);
  }

  // ---------------------------------------------------------------- 8. music
  const wav = Buffer.from(
    'UklGRiQAAABXQVZFZm10IBAAAAABAAEAgD4AAAB9AAACABAAZGF0YQAAAAA=',
    'base64',
  );
  const up = await api('POST', '/api/v1/media', a.accessToken, {
    dataBase64: wav.toString('base64'),
    mimeType: 'audio/wav',
    purpose: 'music',
  });
  if (up.status === 200) {
    const musicAtB = waitEvent(sb, 'room:music');
    const setMusic = await api('POST', `/api/v1/rooms/${room.id}/music`, a.accessToken, {
      mediaUrl: up.body.url,
      title: 'Nhạc test loa',
      durationMs: 30000,
    });
    check('DJ đặt nhạc nền', setMusic.status === 200);
    const mu = await musicAtB;
    check('người 2 nhận room:music', mu?.track?.title === 'Nhạc test loa');
    await api('DELETE', `/api/v1/rooms/${room.id}/music`, a.accessToken);
  } else {
    check('upload nhạc nền', false, `status=${up.status}`);
  }

  // ---------------------------------------------------------------- 9. chat
  const chatAtB = waitEvent(sb, 'chat:message');
  const ack = await emitAck(sa, 'chat:send', { roomId: room.id, type: 'text', text: 'test chat realtime' });
  check('gửi chat', Boolean(ack?.message));
  const cm = await chatAtB;
  check('người 2 nhận chat realtime', cm?.message?.text === 'test chat realtime');

  // ---------------------------------------------------------------- summary
  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length}/${results.length} bước PASS`);
  if (failed.length) {
    console.log('FAILED:');
    for (const f of failed) console.log(`  - ${f.name} ${f.detail}`);
  }

  console.log('\n' + '='.repeat(70));
  console.log('PHÒNG TEST ĐÃ SẴN SÀNG');
  console.log('='.repeat(70));
  console.log(`Mã phòng : ${room.id}`);
  console.log('');
  console.log('BƯỚC TIẾP THEO — test bằng tai trên 2 điện thoại:');
  console.log('');
  console.log(`  1. Máy A: mở app (bản thuyduy) → Live → vào phòng "${room.title}"`);
  console.log('     → bấm mic ở ghế DJ → nói "alo 1 2 3"');
  console.log(`  2. Máy B: mở app (bản chubosua) → Live → vào cùng phòng`);
  console.log('     → nghe máy A, rồi bấm mic ghế của mình → nói lại');
  console.log('  3. Máy A nghe máy B. Nếu cả 2 chiều đều nghe rõ, không vọng,');
  console.log('     không trễ > 0.5s → mic/loa ĐẠT.');
  console.log('  4. Máy B gửi quà "Xoáy ốc ánh sáng" (699💎) → cả 2 máy phải thấy');
  console.log('     hiệu ứng 3D cùng lúc (±0.2s).');
  console.log('  5. Máy A bấm ♪ → chọn 1 bài mp3 trong máy → "Phát cho cả phòng"');
  console.log('     → máy B phải nghe cùng bài, cùng vị trí.');
  console.log('');
  console.log('LƯU Ý: để test đúng "khác mạng", tắt wifi máy B và dùng 4G.');
  console.log('='.repeat(70));

  sa.close();
  sb.close();
  process.exit(failed.length ? 1 : 0);
}

main().catch((e) => {
  console.error('CRASH:', e?.message ?? e);
  process.exit(1);
});
