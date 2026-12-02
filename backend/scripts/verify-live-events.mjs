/**
 * End-to-end check of the two reported symptoms, over real sockets.
 *
 * Symptom: starting a second live left the first visible on a device that is
 * neither in the room nor following the host, and the ended room could still be
 * entered. This script plays both devices and asserts the events a lobby actually
 * receives.
 *
 * Run against a local dev server: `node scripts/verify-live-events.mjs`.
 */
import { io } from 'socket.io-client';

const BASE = process.env.DEMO_BASE ?? 'http://localhost:8091';

async function api(method, path, { token, body } = {}) {
  const res = await fetch(`${BASE}/api/v1${path}`, {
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
    json = text;
  }
  return { status: res.status, body: json };
}

const login = async (email) =>
  (
    await api('POST', '/auth/dev-login', {
      body: { email, platform: 'web', deviceId: `verify-${email}-${Date.now()}` },
    })
  ).body;

const waitFor = (socket, event, timeoutMs = 5000) =>
  new Promise((resolve) => {
    const timer = setTimeout(() => resolve(null), timeoutMs);
    socket.once(event, (payload) => {
      clearTimeout(timer);
      resolve(payload);
    });
  });

const connect = async (token) => {
  const socket = io(BASE, { path: '/rt', transports: ['websocket'], forceNew: true, auth: { token } });
  const ready = waitFor(socket, 'session:ready', 8000);
  await ready;
  return socket;
};

const main = async () => {
  const stamp = Date.now();
  const host = await login(`verify.host.${stamp}@example.com`);
  const observer = await login(`verify.observer.${stamp}@example.com`);

  const observerSocket = await connect(observer.accessToken);
  const events = [];
  observerSocket.on('rooms:changed', (payload) => events.push(payload));

  const first = (await api('POST', '/rooms', { token: host.accessToken, body: { title: 'Live thứ nhất' } })).body;
  console.log('created first', first.id);

  // The host keeps a socket in the room so it is genuinely on air.
  const hostSocket = await connect(host.accessToken);
  hostSocket.emit('room:join', { roomId: first.id });
  await new Promise((r) => setTimeout(r, 500));

  const startedEvent = await waitFor(observerSocket, 'rooms:changed', 3000);
  console.log('observer got start nudge:', Boolean(startedEvent), startedEvent?.reason);

  const second = (await api('POST', '/rooms', { token: host.accessToken, body: { title: 'Live thứ hai' } })).body;
  console.log('created second', second.id);
  await new Promise((r) => setTimeout(r, 1200));

  const list = (await api('GET', '/rooms?limit=50')).body;
  const ids = list.items.map((room) => room.id);
  console.log('first still listed:', ids.includes(first.id));
  console.log('second listed:', ids.includes(second.id));

  const joinOld = await api('POST', `/rooms/${first.id}/join`, { token: observer.accessToken });
  console.log('join ended room status:', joinOld.status, joinOld.body?.error?.code);

  const detailOld = await api('GET', `/rooms/${first.id}`, { token: observer.accessToken });
  console.log('detail of ended room:', detailOld.status, detailOld.body?.status);

  console.log('all rooms:changed payloads:', JSON.stringify(events));
  const ok =
    !ids.includes(first.id) &&
    ids.includes(second.id) &&
    joinOld.status === 410 &&
    detailOld.status === 200 &&
    events.some((event) => event.reason === 'ended') &&
    events.some((event) => event.reason === 'started');
  console.log(ok ? 'PASS' : 'FAIL');

  // Leave the dev lobby as we found it: the host socket is about to close, and
  // without this the room would linger until the reaper notices the heartbeat.
  await api('POST', `/rooms/${second.id}/end`, { token: host.accessToken }).catch(() => {});
  hostSocket.close();
  observerSocket.close();
  process.exitCode = ok ? 0 : 1;
};

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
