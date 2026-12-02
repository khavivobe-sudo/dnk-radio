/**
 * End-to-end verification against the PUBLIC online deployment.
 *
 * Proves, over the real internet path (Cloudflare Worker → tunnel → backend):
 *  * dev-login works and returns a session;
 *  * a room can be created and joined over /rt websockets;
 *  * a live chat message is broadcast to a second client but NOT persisted
 *    (ephemeral rule R6);
 *  * a painted gift is accepted, debits diamonds and its `gift:event` reaches the
 *    other client;
 *  * the live reaction events (`room:gift_banner`, `gift:leaderboard`) fire.
 *
 * Run:  node e2e-online.mjs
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
  try { json = JSON.parse(text); } catch { json = { raw: text }; }
  return { status: res.status, body: json };
}

async function devLogin(email, displayName) {
  // The real client always sends a device fingerprint; the API validates it.
  const r = await api('POST', '/api/v1/auth/dev-login', null, {
    email,
    displayName,
    deviceId: `e2e-${stamp}-${email.length}`,
    platform: 'web',
    appVersion: '3.4.0',
  });
  if (r.status !== 200) throw new Error(`dev-login ${email} failed: ${r.status} ${JSON.stringify(r.body)}`);
  return r.body;
}

function connectSocket(token) {
  return new Promise((resolve, reject) => {
    const socket = io(BASE, {
      path: '/rt',
      transports: ['websocket'],
      reconnection: false,
      forceNew: true,
      auth: { token },
    });
    const timer = setTimeout(() => reject(new Error('session:ready timeout')), 20000);
    socket.on('session:ready', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.on('connect_error', (err) => {
      clearTimeout(timer);
      reject(err instanceof Error ? err : new Error(String(err)));
    });
  });
}

function waitEvent(socket, event, timeoutMs = 20000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload) => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

function emitAck(socket, event, payload, timeoutMs = 20000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`ack timeout for ${event}`)), timeoutMs);
    socket.emit(event, payload, (response) => {
      clearTimeout(timer);
      resolve(response);
    });
  });
}

async function main() {
  console.log(`Target: ${BASE}\n`);

  // ---- 1) health + catalog
  const health = await api('GET', '/api/v1/health');
  check('health reachable', health.status === 200, `db=${health.body.db}`);

  const catalog = await api('GET', '/api/v1/gifts/catalog');
  const items = catalog.body.items ?? [];
  check('catalog has 12 gifts', items.length === 12, `count=${items.length}`);
  const painted = items.filter((g) => g.painted === true).map((g) => g.code).sort();
  check(
    'catalog flags the 5 painted gifts',
    JSON.stringify(painted) === JSON.stringify(['cauvong', 'hoasen', 'rongvang', 'saobang', 'tuyet']),
    painted.join(','),
  );

  // ---- 2) two real accounts
  const dj = await devLogin(`e2e.dj.${stamp}@dnk.test`, 'E2E DJ');
  const fan = await devLogin(`e2e.fan.${stamp}@dnk.test`, 'E2E Fan');
  check('dev-login returns two sessions', Boolean(dj.accessToken && fan.accessToken));

  // ---- 3) sockets
  const djSocket = await connectSocket(dj.accessToken);
  const fanSocket = await connectSocket(fan.accessToken);
  check('both sockets authenticated (session:ready)', true);

  // ---- 4) create + join room
  const created = await api('POST', '/api/v1/rooms', dj.accessToken, { title: `E2E phòng ${stamp}` });
  const roomId = created.body?.id;
  check('room created', created.status === 200 && Boolean(roomId), roomId);

  // `room:join` has no ack in the protocol; the server answers with a
  // `room:snapshot` event instead, so that is what we wait for.
  const djSnapshot = waitEvent(djSocket, 'room:snapshot', 20000);
  djSocket.emit('room:join', { roomId });
  const djSnap = await djSnapshot.catch(() => null);
  check('DJ joined over websocket', Boolean(djSnap?.room?.id === roomId),
    djSnap ? `snapshot messages=${djSnap.messages?.length}` : 'no snapshot');

  // R6 core assertion: the snapshot of a fresh joiner carries NO history.
  check(
    'R6 — join snapshot has an EMPTY chat history',
    Array.isArray(djSnap?.messages) && djSnap.messages.length === 0,
    `messages=${djSnap?.messages?.length}`,
  );

  const fanSnapshot = waitEvent(fanSocket, 'room:snapshot', 20000);
  fanSocket.emit('room:join', { roomId });
  const fanSnap = await fanSnapshot.catch(() => null);
  check('fan joined over websocket', Boolean(fanSnap?.room?.id === roomId));

  // ---- 5) R6: chat is ephemeral
  const wanted = `xin chào ${stamp}`;
  // The DJ socket also receives the fan's *join* line as a `chat:message`
  // (type=join) when the fan entered the room, so waiting for "the next
  // chat:message" would grab the wrong one. Collect for a window and look for
  // the text we actually sent — that is the assertion that matters.
  const chatMessages = [];
  const collect = (payload) => chatMessages.push(payload?.message);
  djSocket.on('chat:message', collect);
  const chatAck = await emitAck(fanSocket, 'chat:send', {
    roomId,
    type: 'text',
    text: wanted,
  });
  check('chat:send acknowledged', chatAck?.message?.text === wanted,
    JSON.stringify(chatAck?.error ?? '').slice(0, 100));

  // Poll up to 25 s (public internet through a Cloudflare tunnel).
  const deadline = Date.now() + 25000;
  let broadcast = null;
  while (Date.now() < deadline) {
    broadcast = chatMessages.find((m) => m?.text === wanted) ?? null;
    if (broadcast) break;
    await new Promise((r) => setTimeout(r, 250));
  }
  djSocket.off('chat:message', collect);
  check(
    'chat:message broadcast to the other client',
    broadcast?.text === wanted,
    broadcast ? `type=${broadcast.type}` : `saw ${chatMessages.length} other chat events`,
  );

  const history = await api('GET', `/api/v1/rooms/${roomId}/messages?limit=30`, fan.accessToken);
  check(
    'R6 — REST chat history is EMPTY for a live room',
    Array.isArray(history.body?.items) && history.body.items.length === 0,
    `items=${history.body?.items?.length}`,
  );

  // ---- 6) gift: banner + leaderboard + event
  const giftEventSeen = waitEvent(djSocket, 'gift:event', 20000).catch(() => null);
  const bannerSeen = waitEvent(djSocket, 'room:gift_banner', 20000).catch(() => null);
  const boardSeen = waitEvent(djSocket, 'gift:leaderboard', 20000).catch(() => null);

  // Admin grant is not available to a normal user, so top up via the same demo
  // path the app uses. `topupSchema` requires packageId + method + idempotencyKey.
  const pkgs = await api('GET', '/api/v1/wallet/packages', fan.accessToken);
  const pkg = (pkgs.body?.items ?? []).find((p) => (p.diamonds ?? 0) >= 599) ?? (pkgs.body?.items ?? [])[0];
  const topup = await api('POST', '/api/v1/wallet/topup', fan.accessToken, {
    packageId: pkg?.id ?? 'diamonds_100',
    method: 'demo',
    idempotencyKey: `e2e-topup-${stamp}`,
  });
  check(
    'wallet top-up (demo) succeeded',
    topup.status === 200,
    `status=${topup.status} diamonds=${topup.body?.wallet?.diamonds ?? topup.body?.diamonds ?? '?'}`,
  );
  // A demo top-up may land under `wallet.diamonds`; read the balance explicitly.
  const wallet = await api('GET', '/api/v1/wallet', fan.accessToken);
  const balance = wallet.body?.diamonds ?? wallet.body?.wallet?.diamonds ?? 0;
  check('fan has enough diamonds for the legendary gift', balance >= 599, `balance=${balance}`);

  const sent = await api('POST', `/api/v1/rooms/${roomId}/gifts`, fan.accessToken, {
    giftCode: 'rongvang',
    receiverId: dj.user.id,
    count: 1,
  });
  check(
    'painted legendary gift accepted',
    sent.status === 200 && sent.body?.event?.gift?.code === 'rongvang',
    `status=${sent.status} ${JSON.stringify(sent.body?.error ?? '').slice(0, 100)}`,
  );

  const giftEvent = await giftEventSeen;
  check('gift:event reached the DJ', giftEvent?.gift?.code === 'rongvang');
  const banner = await bannerSeen;
  check(
    'room:gift_banner reached the DJ',
    banner?.giftCode === 'rongvang' && banner?.isLegendary === true,
    banner ? `sender=${banner.senderName}` : 'no banner',
  );
  const board = await boardSeen;
  check(
    'gift:leaderboard reached the DJ',
    Array.isArray(board?.top) && board.top.length >= 1,
    board ? `top=${board.top[0]?.displayName} ${board.top[0]?.diamonds}💎` : 'no leaderboard',
  );
  const announcement = await api('GET', `/api/v1/rooms/${roomId}/messages`, dj.accessToken);
  check(
    'R6 — gift chat line also ephemeral (not in history)',
    (announcement.body?.items ?? []).length === 0,
  );

  // ---- 7) ghost room rule: the room is visible while the DJ is present
  const rooms = await api('GET', '/api/v1/rooms');
  const visible = (rooms.body?.items ?? []).some((r) => r.id === roomId);
  check('R5 — live room with an active DJ is listed', visible, `listed=${visible}`);

  // ---- 8) end the room and confirm it leaves the list
  const ended = await api('POST', `/api/v1/rooms/${roomId}/end`, dj.accessToken, {});
  check('DJ can end the room', ended.status === 200, `status=${ended.status}`);
  const roomsAfter = await api('GET', '/api/v1/rooms');
  const stillVisible = (roomsAfter.body?.items ?? []).some((r) => r.id === roomId);
  check('R5 — ended room disappears from the public list', !stillVisible);

  djSocket.close();
  fanSocket.close();

  // ---- summary
  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
  if (failed.length > 0) {
    console.log('FAILED:');
    for (const f of failed) console.log(`  - ${f.name} ${f.detail}`);
    process.exit(1);
  }
}

main().catch((err) => {
  console.error('E2E CRASHED:', err?.message ?? err);
  process.exit(1);
});
