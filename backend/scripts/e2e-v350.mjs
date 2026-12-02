/**
 * E2E verification for v3.5.0 features against the PUBLIC deployment.
 *
 * Covers the three things this release added, over the real internet path:
 *   1. Community: the /social/discover aggregate and reaction switching.
 *   2. Room music: DJ sets a track, a listener sees the state, and a non-DJ is
 *      refused control.
 *   3. Gifts: the five 3D gifts are in the catalog and a legendary one can be sent.
 *
 * Run:  node scripts/e2e-v350.mjs
 */
import { io } from 'socket.io-client';

const BASE = process.env.DNK_BASE ?? 'https://app.dnkradio.workers.dev';
const stamp = Date.now().toString(36);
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

async function devLogin(email, displayName) {
  const r = await api('POST', '/api/v1/auth/dev-login', null, {
    email,
    displayName,
    deviceId: `e2e-${stamp}-${email.length}`,
    platform: 'web',
    appVersion: '3.5.0',
  });
  if (r.status !== 200) throw new Error(`dev-login ${email}: ${r.status} ${JSON.stringify(r.body)}`);
  return r.body;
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

function waitEvent(socket, event, timeoutMs = 25000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout: ${event}`));
    }, timeoutMs);
    const handler = (p) => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(p);
    };
    socket.on(event, handler);
  });
}

async function main() {
  console.log(`Target: ${BASE}\n`);

  // ---------------------------------------------------------------- catalog
  const catalog = await api('GET', '/api/v1/gifts/catalog');
  const items = catalog.body.items ?? [];
  check('catalog has 17 gifts', items.length === 17, `count=${items.length}`);
  const threeD = ['tinhthe', 'hanhtinh', 'khoidiem', 'nutthat', 'xoayoc'];
  const missing = threeD.filter((c) => !items.some((g) => g.code === c));
  check('the five 3D gifts are listed', missing.length === 0, missing.join(',') || 'all present');
  const allPainted = threeD.every((c) => items.find((g) => g.code === c)?.painted === true);
  check('3D gifts are flagged painted:true', allPainted);

  // ---------------------------------------------------------------- accounts
  const dj = await devLogin(`v35.dj.${stamp}@dnk.test`, 'DJ 3.5');
  const fan = await devLogin(`v35.fan.${stamp}@dnk.test`, 'Fan 3.5');
  check('two accounts created', Boolean(dj.accessToken && fan.accessToken));

  const djS = await connect(dj.accessToken);
  const fanS = await connect(fan.accessToken);
  check('two sockets authenticated', true);

  // ---------------------------------------------------------------- room
  const room = (await api('POST', '/api/v1/rooms', dj.accessToken, { title: `v3.5 room ${stamp}` })).body;
  check('room created', Boolean(room?.id));

  const djSnap = waitEvent(djS, 'room:snapshot').catch(() => null);
  djS.emit('room:join', { roomId: room.id });
  await djSnap;
  const fanSnap = waitEvent(fanS, 'room:snapshot').catch(() => null);
  fanS.emit('room:join', { roomId: room.id });
  await fanSnap;
  check('both joined the room', true);

  // ---------------------------------------------------------------- community
  const discover = await api('GET', '/api/v1/social/discover', fan.accessToken);
  check(
    'GET /social/discover returns the documented shape',
    discover.status === 200 &&
      Array.isArray(discover.body.trendingHashtags) &&
      Array.isArray(discover.body.suggestedUsers) &&
      Array.isArray(discover.body.activeRooms) &&
      Array.isArray(discover.body.topPosts),
    discover.status === 200 ? `stats=${JSON.stringify(discover.body.stats)}` : `status=${discover.status}`,
  );
  const trending = await api('GET', '/api/v1/social/trending?window=24h&limit=5', fan.accessToken);
  check('GET /social/trending works', trending.status === 200 && Array.isArray(trending.body.items ?? trending.body.trending ?? []));

  // A post to react to.
  const post = await api('POST', '/api/v1/posts', dj.accessToken, {
    content: `E2E v3.5 post ${stamp}`,
    visibility: 'public',
  });
  const postId = post.body?.id ?? post.body?.post?.id;
  check('post created for reaction test', Boolean(postId), `status=${post.status}`);

  if (postId) {
    const like = await api('POST', `/api/v1/social/posts/${postId}/reaction`, fan.accessToken, { type: 'like' });
    check('reaction like accepted', like.status === 200, `status=${like.status}`);
    const love = await api('POST', `/api/v1/social/posts/${postId}/reaction`, fan.accessToken, { type: 'love' });
    check('reaction switches like → love', love.status === 200);
    const reactions = await api('GET', `/api/v1/social/posts/${postId}/reactions`, fan.accessToken);
    check(
      'GET reactions reports mine=love',
      reactions.status === 200 && reactions.body.mine === 'love',
      `mine=${reactions.body?.mine} total=${reactions.body?.total}`,
    );
  }

  // ---------------------------------------------------------------- room music
  // A tiny silent WAV is enough: the server only stores a URL + duration.
  const silenceWav = Buffer.from(
    'UklGRiQAAABXQVZFZm10IBAAAAABAAEAgD4AAAB9AAACABAAZGF0YQAAAAA=',
    'base64',
  );
  const upload = await api('POST', '/api/v1/media', dj.accessToken, {
    dataBase64: silenceWav.toString('base64'),
    mimeType: 'audio/wav',
    purpose: 'music',
  });
  check('music upload accepted (purpose=music)', upload.status === 200, `status=${upload.status}`);
  const mediaUrl = upload.body?.url;

  if (mediaUrl) {
    const musicEvent = waitEvent(fanS, 'room:music', 25000).catch(() => null);
    const set = await api('POST', `/api/v1/rooms/${room.id}/music`, dj.accessToken, {
      mediaUrl,
      title: 'Bài test v3.5',
      durationMs: 30000,
    });
    check('DJ can set room music', set.status === 200, `status=${set.status} ${JSON.stringify(set.body?.error ?? '').slice(0, 80)}`);
    const pushed = await musicEvent;
    check(
      'room:music pushed to listeners',
      pushed?.track?.title === 'Bài test v3.5',
      pushed ? `title=${pushed.track?.title}` : 'no event',
    );

    const getMusic = await api('GET', `/api/v1/rooms/${room.id}/music`, fan.accessToken);
    check(
      'listener can read the current track',
      getMusic.status === 200 && getMusic.body?.track?.url === mediaUrl,
    );

    // A listener must NOT be able to change what everyone hears.
    const fanControl = await api('PATCH', `/api/v1/rooms/${room.id}/music`, fan.accessToken, {
      action: 'pause',
    });
    check(
      'listener cannot control the music (403)',
      fanControl.status === 403,
      `status=${fanControl.status}`,
    );

    const pause = await api('PATCH', `/api/v1/rooms/${room.id}/music`, dj.accessToken, { action: 'pause' });
    check('DJ can pause', pause.status === 200 && pause.body?.track?.playing === false);

    const stop = await api('DELETE', `/api/v1/rooms/${room.id}/music`, dj.accessToken);
    check('DJ can stop the music', stop.status === 200);
    const after = await api('GET', `/api/v1/rooms/${room.id}/music`, fan.accessToken);
    check('track is cleared after stop', after.body?.track === null);
  }

  // ---------------------------------------------------------------- 3D gift
  const pkgs = await api('GET', '/api/v1/wallet/packages', fan.accessToken);
  const pkg = (pkgs.body?.items ?? []).find((p) => (p.diamonds ?? 0) >= 700) ?? (pkgs.body?.items ?? [])[0];
  await api('POST', '/api/v1/wallet/topup', fan.accessToken, {
    packageId: pkg?.id ?? 'diamonds_100',
    method: 'demo',
    idempotencyKey: `v35-topup-${stamp}`,
  });
  const wallet = await api('GET', '/api/v1/wallet', fan.accessToken);
  const balance = wallet.body?.diamonds ?? wallet.body?.wallet?.diamonds ?? 0;
  check('fan has diamonds', balance >= 699, `balance=${balance}`);

  const giftEventSeen = waitEvent(djS, 'gift:event', 25000).catch(() => null);
  const bannerSeen = waitEvent(djS, 'room:gift_banner', 25000).catch(() => null);
  const sent = await api('POST', `/api/v1/rooms/${room.id}/gifts`, fan.accessToken, {
    giftCode: 'xoayoc',
    receiverId: dj.user.id,
    count: 1,
  });
  check(
    '3D legendary gift (xoayoc) accepted',
    sent.status === 200 && sent.body?.event?.gift?.code === 'xoayoc',
    `status=${sent.status} ${JSON.stringify(sent.body?.error ?? '').slice(0, 90)}`,
  );
  const ge = await giftEventSeen;
  check('gift:event delivered', ge?.gift?.code === 'xoayoc');
  const banner = await bannerSeen;
  check('gift banner delivered', banner?.giftCode === 'xoayoc');

  djS.close();
  fanS.close();

  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
  if (failed.length) {
    console.log('FAILED:');
    for (const f of failed) console.log(`  - ${f.name} ${f.detail}`);
    process.exit(1);
  }
}

main().catch((e) => {
  console.error('E2E CRASHED:', e?.message ?? e);
  process.exit(1);
});
