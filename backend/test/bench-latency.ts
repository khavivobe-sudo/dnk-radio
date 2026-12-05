/** Latency benchmark: seeds a realistic dataset and times the hot read/write endpoints. Not part of run-all. */
import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';

const server = await startTestServer();
const db = server.runtime.db;
const t0 = Date.now();

// ---- seed: 300 users, 40 live rooms, 1500 posts, follows, one busy DM thread (2000 msgs)
const users: any[] = [];
for (let i = 0; i < 300; i += 1) users.push(await server.devLogin(uniqueEmail(`bench${i}`), { deviceId: `bench-dev-${i}` }));
const me = users[0];
const now = Date.now();
await db.run('BEGIN');
for (let i = 1; i < 300; i += 1) {
  await db.run('INSERT INTO follows (follower_id, following_id, created_at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING', [me.user.id, users[i].user.id, now]);
}
await db.run('COMMIT');
for (let i = 0; i < 40; i += 1) {
  await server.api('POST', '/api/v1/rooms', { token: users[i + 1].accessToken, body: { title: `Bench room ${i}`, topic: 'chat' } });
}
for (let i = 0; i < 1500; i += 1) {
  await db.run(
    'INSERT INTO posts (id, author_id, content, mood, image_urls, like_count, comment_count, share_count, created_at, updated_at) VALUES (?, ?, ?, ?, ?, 0, 0, 0, ?, ?)',
    [`bp${i}`, users[1 + (i % 299)].user.id, `Post number ${i} #radio`, 'neutral', '[]', now - i * 1000, now - i * 1000],
  ).catch(() => undefined);
}
console.log(`seeded in ${Date.now() - t0} ms`);

async function time(label: string, fn: () => Promise<any>, n = 30) {
  const ms: number[] = [];
  for (let i = 0; i < n; i += 1) {
    const s = performance.now();
    const r = await fn();
    ms.push(performance.now() - s);
    if (r && r.status >= 500) console.log(`  !! ${label} -> ${r.status}`);
  }
  ms.sort((a, b) => a - b);
  const p = (q: number) => ms[Math.min(ms.length - 1, Math.floor(q * ms.length))].toFixed(1);
  console.log(`${label.padEnd(34)} p50=${p(0.5).padStart(6)}ms p95=${p(0.95).padStart(6)}ms max=${ms[ms.length - 1].toFixed(1).padStart(6)}ms`);
}

const t = me.accessToken;
await time('GET /rooms', () => server.api('GET', '/api/v1/rooms', { token: t }));
await time('GET /feed', () => server.api('GET', '/api/v1/feed', { token: t }));
await time('GET /discover', () => server.api('GET', '/api/v1/discover', { token: t }));
await time('GET /trending-v2', () => server.api('GET', '/api/v1/trending-v2', { token: t }));
await time('GET /conversations', () => server.api('GET', '/api/v1/conversations', { token: t }));
await time('GET /users/following/live', () => server.api('GET', '/api/v1/users/following/live', { token: t }));
await time('GET /suggested-users', () => server.api('GET', '/api/v1/suggested-users', { token: t }));
await time('GET /activity', () => server.api('GET', '/api/v1/activity', { token: t }));
await time('GET /leaderboard', () => server.api('GET', '/api/v1/leaderboard', { token: t }));
await time('GET /users/search?q=bench', () => server.api('GET', '/api/v1/users/search?q=bench', { token: t }));
await time('GET /rtc/ice', () => server.api('GET', '/api/v1/rtc/ice', { token: t }));

// DM: create a conversation and a busy thread
const conv = await server.api('POST', '/api/v1/conversations', { token: t, body: { userId: users[1].user.id } });
const convId = conv.body?.id ?? conv.body?.conversation?.id;
if (convId) {
  await time('POST dm message', () => server.api('POST', `/api/v1/conversations/${convId}/messages`, { token: t, body: { text: 'hello bench', clientId: String(Math.random()) } }), 60);
  await time('GET dm messages', () => server.api('GET', `/api/v1/conversations/${convId}/messages`, { token: t }));
} else {
  console.log('could not create conversation', conv.status, JSON.stringify(conv.body).slice(0, 200));
}
await server.close();
process.exit(0);
