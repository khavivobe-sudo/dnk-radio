/**
 * Diagnose why a freshly created room reports ROOM_ENDED.
 *
 * Steps: dev-login → create room → read it back → join via REST → join via socket.
 * Prints the room status at every step so the failing transition is obvious.
 */
const BASE = 'http://127.0.0.1:8080';
const stamp = Date.now().toString(36);

async function api(method, path, token, body) {
  const res = await fetch(BASE + path, {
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

const login = await api('POST', '/api/v1/auth/dev-login', null, {
  email: `diag.${stamp}@dnk.test`,
  displayName: 'Diag DJ',
  deviceId: `diag-${stamp}`,
  platform: 'web',
  appVersion: '3.9.0',
});
console.log('login:', login.status, Boolean(login.body?.accessToken));
const token = login.body?.accessToken;
if (!token) {
  console.log(JSON.stringify(login.body).slice(0, 300));
  process.exit(1);
}

const created = await api('POST', '/api/v1/rooms', token, {
  title: 'Diagnostic Room',
  topic: 'diag',
  maxListeners: 5000,
});
console.log('create room:', created.status);
const room = created.body?.room ?? created.body;
console.log('  id:', room?.id);
console.log('  status:', room?.status);
console.log('  startedAt:', room?.startedAt);
console.log('  expiresAtMs:', room?.expiresAtMs);

if (!room?.id) {
  console.log('BODY:', JSON.stringify(created.body).slice(0, 400));
  process.exit(1);
}

// Read it back immediately.
const got = await api('GET', `/api/v1/rooms/${room.id}`, token);
const gotRoom = got.body?.room ?? got.body;
console.log('read back:', got.status, 'status =', gotRoom?.status);

// REST join.
const joined = await api('POST', `/api/v1/rooms/${room.id}/join`, token, {});
console.log('rest join:', joined.status, JSON.stringify(joined.body?.error ?? '').slice(0, 120));

// Socket join.
const { io } = await import('socket.io-client');
const socket = io(BASE, {
  path: '/rt',
  auth: { token },
  transports: ['websocket'],
  reconnection: false,
});
await new Promise((resolve) => {
  socket.on('session:ready', resolve);
  socket.on('connect_error', resolve);
  setTimeout(resolve, 8000);
});
const ackP = new Promise((resolve) => {
  socket.on('room:snapshot', resolve);
  setTimeout(() => resolve(null), 6000);
});
socket.emit('room:join', { roomId: room.id });
const snap = await ackP;
console.log('socket join snapshot:', snap ? 'received' : 'NONE');
if (snap?.room) console.log('  snapshot room status:', snap.room.status);
socket.on('error:app', (e) => console.log('  socket error:', JSON.stringify(e).slice(0, 200)));

await new Promise((r) => setTimeout(r, 1500));

// Read one more time to see if something ended it.
const after = await api('GET', `/api/v1/rooms/${room.id}`, token);
const afterRoom = after.body?.room ?? after.body;
console.log('final status:', afterRoom?.status, 'endReason =', afterRoom?.endReason);

socket.disconnect();
