/**
 * Probe the shape of GET /rooms/:id so the load test can read `status` correctly.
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
  email: `shape.${stamp}@dnk.test`,
  displayName: 'Shape Probe',
  deviceId: `shape-${stamp}`,
  platform: 'web',
});
const token = login.body?.accessToken;

const created = await api('POST', '/api/v1/rooms', token, {
  title: 'Shape Probe Room',
  topic: 'probe',
  maxListeners: 100,
});
const room = created.body?.room ?? created.body;
console.log('create keys:', Object.keys(created.body));
console.log('  room.id:', room?.id, ' status:', room?.status);

const got = await api('GET', `/api/v1/rooms/${room.id}`, token);
console.log('\nGET /rooms/:id status:', got.status);
console.log('  top-level keys:', Object.keys(got.body));
console.log('  body.room keys:', got.body?.room ? Object.keys(got.body.room) : '(no .room)');
console.log('  body.status:', got.body?.status);
console.log('  body.room.status:', got.body?.room?.status);
console.log('\nfull body (first 500 chars):');
console.log(JSON.stringify(got.body).slice(0, 500));
