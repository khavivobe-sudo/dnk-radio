/**
 * Local-only demo data for a visual check.
 *
 * Talks to a running dev server over HTTP only — it never opens the DB, so it
 * cannot corrupt a real dataset by accident. Delete after the demo.
 */
import { io } from 'socket.io-client';

const BASE = process.env.DEMO_BASE ?? 'http://localhost:8091';

/**
 * Every session this script holds, keyed by its own access token, so a retry
 * after TOKEN_EXPIRED refreshes the caller's session and not someone else's.
 */
const sessions = new Map();

async function rawApi(method, path, { token, body } = {}) {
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
  return { res, text, json };
}

/** Registers a login and returns it. */
function keep(session) {
  sessions.set(session.accessToken, session);
  return session;
}

async function api(method, path, { token, body } = {}) {
  let result = await rawApi(method, path, { token, body });
  // Access tokens live 15 minutes. A long seed run can outlive its own login, so
  // refresh that one session once and retry rather than dying halfway.
  const stale = sessions.get(token);
  if (result.res.status === 401 && result.json?.error?.code === 'TOKEN_EXPIRED' && stale) {
    const { email, displayName } = stale.user;
    const fresh = await rawApi('POST', '/auth/dev-login', {
      body: { email, displayName, deviceId: `demo-${email}`, platform: 'web' },
    });
    if (fresh.res.ok) {
      sessions.delete(token);
      keep(Object.assign(stale, fresh.json));
      result = await rawApi(method, path, { token: stale.accessToken, body });
    }
  }
  if (!result.res.ok) throw new Error(`${method} ${path} -> ${result.res.status}: ${result.text.slice(0, 300)}`);
  return result.json;
}

// 1x1 → rendered as a gradient tile in the grid.
const PNG =
  'iVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAYAAAD0eNT6AAAAAXNSR0IArs4c6QAAIABJREFUeF7s' +
  'wAEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
  'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

// One host per room: a DJ can only hold one live at a time, so reusing a host
// would end their earlier room and shrink the demo.
const PEOPLE = [
  { email: 'demo.lan@example.com', displayName: 'Ngọc Lan' },
  { email: 'demo.minh@example.com', displayName: 'Hoàng Minh' },
  { email: 'demo.thu@example.com', displayName: 'Thu Hà' },
  { email: 'demo.bao@example.com', displayName: 'Gia Bảo' },
  { email: 'demo.linh@example.com', displayName: 'Khánh Linh' },
  { email: 'demo.khoa@example.com', displayName: 'Đức Khoa' },
];

const TITLES = [
  { title: 'Đêm ca trầm', topic: 'Nhạc chill khuya', tags: ['chill', 'khuya'] },
  { title: 'Góc nhỏ Sài Gòn', topic: 'Kể chuyện đường phố', tags: ['story'] },
  { title: 'Mưa trên phím đàn', topic: 'Piano mưa', tags: ['piano'] },
  { title: 'Radio 3 giờ sáng', topic: 'Cho người khó ngủ', tags: ['late'] },
  { title: 'Sân thượng hoàng hôn', topic: 'Nhạc vàng thập niên 90', tags: ['retro'] },
  { title: 'Tiếng hát bên hồ', topic: 'Acoustic ngoài trời', tags: ['acoustic'] },
];

const CAPTIONS = [
  'Một tối nhiều sao quá.',
  'Thành phố này đẹp nhất là lúc đèn vừa lên.',
  'Ai còn thức thì vào nghe cùng nhé.',
  'Hôm nay trời lành, ngồi đâu cũng mát.',
  'Ghi lại một chút trước khi tắt máy.',
  'Cảm ơn những ai đã ở lại tới cuối.',
];

const main = async () => {
  // Log in once per person per run, in memory only. A token cached on disk would
  // only ever hand back an expired one on the next run.
  const login = async (person) => {
    const fresh = await rawApi('POST', '/auth/dev-login', {
      body: { ...person, deviceId: `demo-${person.email}`, platform: 'web' },
    });
    if (!fresh.res.ok) throw new Error(`dev-login ${person.email} -> ${fresh.res.status}: ${fresh.text.slice(0, 200)}`);
    return keep(fresh.json);
  };

  const owner = await login({ email: 'demo.owner@example.com', displayName: 'Chủ sân' });
  console.log('owner', owner.user.id);

  const friends = [];
  for (const person of PEOPLE) {
    friends.push(await login(person));
  }

  const media = await api('POST', '/media', {
    token: owner.accessToken,
    body: { dataBase64: PNG, mimeType: 'image/png', purpose: 'post' },
  });
  console.log('media', media.url);

  const posts = [];
  for (let i = 0; i < CAPTIONS.length; i++) {
    const author = i % 2 === 0 ? owner : friends[i % friends.length];
    posts.push(
      await api('POST', '/posts', {
        token: author.accessToken,
        body: {
          content: CAPTIONS[i],
          imageUrls: [media.url],
          mood: i % 2 === 0 ? 'chill' : 'neutral',
        },
      }),
    );
  }
  posts.push(
    await api('POST', '/posts', {
      token: owner.accessToken,
      body: {
        content: 'Chỉ dành cho người theo dõi thôi nhé.',
        imageUrls: [media.url],
        visibility: 'followers',
      },
    }),
  );
  console.log('posts', posts.length);

  // Engagement so the grid has something to rank.
  for (let i = 0; i < posts.length; i++) {
    for (let k = 0; k <= i % 3; k++) {
      const fan = friends[(i + k) % friends.length];
      await api('POST', `/posts/${posts[i].id}/like`, { token: fan.accessToken }).catch(() => {});
      await api('POST', `/posts/${posts[i].id}/comments`, {
        token: fan.accessToken,
        body: { content: 'Hay quá.' },
      }).catch(() => {});
    }
  }
  console.log('engagement done');

  // The demo was leaving a pile of "live" rooms whose hosts never connected a
  // socket. Since the heartbeat became the definition of on-air, those rooms are
  // correctly swept after two minutes — which left the demo empty. The fix is to
  // make the demo honest: each host keeps a socket joined to their own room, so
  // the room is genuinely on air exactly as it would be in production.
  //
  // Every host gets at most one room. A second `POST /rooms` by the same DJ ends
  // their first one, which is the very rule this demo exists to show working.
  const rooms = [];
  const sockets = [];
  if (TITLES.length > friends.length + 1) {
    throw new Error(`need ${TITLES.length} distinct hosts but have ${friends.length + 1}`);
  }
  for (let i = 0; i < TITLES.length; i++) {
    const host = i === 0 ? owner : friends[i - 1];
    const room = await api('POST', '/rooms', { token: host.accessToken, body: TITLES[i] });
    rooms.push(room);

    const hostSocket = io(BASE, {
      path: '/rt',
      transports: ['websocket'],
      forceNew: true,
      auth: { token: host.accessToken },
    });
    await new Promise((resolve) => {
      const done = () => resolve(undefined);
      hostSocket.once('session:ready', done);
      hostSocket.once('connect_error', done);
      setTimeout(done, 5000);
    });
    hostSocket.demoRoomId = room.id;
    sockets.push(hostSocket);
    hostSocket.emit('room:join', { roomId: room.id });

    for (let k = 0; k < 1 + (i % 3); k++) {
      const listener = friends[(i + k) % friends.length];
      if (listener === host) continue;
      await api('POST', `/rooms/${room.id}/join`, { token: listener.accessToken }).catch(() => {});
    }
  }
  console.log('rooms', rooms.map((r) => `${r.title} (${r.id})`).join('\n  '));

  // One follower per author so the locked post has someone who can read it.
  await api('POST', `/users/${owner.user.id}/follow`, { token: friends[0].accessToken }).catch(() => {});

  // Keep the hosts connected while the demo is up; Ctrl-C closes them and the
  // rooms then expire naturally, which is the behaviour under test.
  console.log(JSON.stringify({ ok: true, ownerEmail: 'demo.owner@example.com', rooms: rooms.length }, null, 2));
  console.log('demo hosts are connected — press Ctrl-C to release the rooms');
  const keepAlive = setInterval(() => {
    for (const socket of sockets) socket.emit('rtc:announce', { roomId: socket.demoRoomId, micOn: false });
  }, 20_000);
  process.on('SIGINT', () => {
    clearInterval(keepAlive);
    for (const socket of sockets) socket.close();
    process.exit(0);
  });
};

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
