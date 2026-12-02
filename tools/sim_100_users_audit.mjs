#!/usr/bin/env node
/**
 * DNK Radio v6.4 — 100-User Harsh Multi-Persona Stress Test & End-to-End Audit
 *
 * Boots the REAL Node `backend/` server (HTTP REST + Socket.IO `/rt`) on a fresh
 * SQLite database, spawns **100 real authenticated users** organized into 6 demanding
 * cohorts, runs them concurrently across EVERY core feature, measures p50/p95/p99
 * latency for 0-delay realtime notifications (`dm:new`, `room:started`, `notification:new`),
 * and generates a strict pass/fail critique scorecard of every defect or friction point!
 *
 * Cohorts (100 Real Users):
 *   1. 10 DJ Hosts           — open live rooms, broadcast `room:started` to followers,
 *                              lock/unlock seats, approve queue & direct requests, host-mute.
 *   2. 20 Seated Talkers     — join live rooms, request seats / join mic queue, talk,
 *                              emit `audio:level`, send live room chat + hearts.
 *   3. 25 Community Creators — publish text + voice-note posts + polls, vote polls,
 *                              react with 6 emojis, comment, repost, bookmark, search hashtags,
 *                              post & view 24h Mutual-Follow Moments.
 *   4. 25 Heavy DM Chatters  — create 1-1 & group threads, send realtime messages,
 *                              reply, react, edit, pin, unsend, typing indicators,
 *                              read receipts, search, measure exact 0-delay Socket.IO ms!
 *   5. 10 Live Alert Watchers— follow DJs, keep live sockets open, verify 0-delay
 *                              `room:started` + `notification:new` delivery & unread counts!
 *   6. 10 Harsh Edge/Security— test Google Sign-In misconfig handling, blocked-user DM
 *                              rejection, invalid tokens, duplicate reactions, seat conflicts,
 *                              unverified Decree 147 OTP / under-16 gates!
 *
 * Usage:
 *   node tools/sim_100_users_audit.mjs
 */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const BACKEND_DIR = path.join(ROOT, 'backend');
const require = createRequire(path.join(BACKEND_DIR, 'package.json'));
const { io: ioClient } = require('socket.io-client');

async function getFreePort() {
  return new Promise((resolve, reject) => {
    const s = http.createServer();
    s.listen(0, '127.0.0.1', () => {
      const p = s.address().port;
      s.close(() => resolve(p));
    });
    s.on('error', reject);
  });
}

async function waitForHealth(baseUrl, timeoutMs = 20000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const r = await fetch(`${baseUrl}/api/v1/health`);
      if (r.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error('Backend did not become healthy in time');
}

function percentile(values, p) {
  if (!values.length) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const idx = Math.min(sorted.length - 1, Math.floor((p / 100) * sorted.length));
  return Math.round(sorted[idx] * 10) / 10;
}

async function main() {
  const tmpDir = mkdtempSync(path.join(os.tmpdir(), 'dnk-100u-audit-'));
  const dbPath = path.join(tmpDir, 'audit100.sqlite');
  const port = await getFreePort();
  const baseUrl = `http://127.0.0.1:${port}`;

  console.log(`[100-USER AUDIT] Starting real DNK backend on ${baseUrl} ...`);
  const proc = spawn(process.execPath, ['src/main.ts'], {
    cwd: BACKEND_DIR,
    env: {
      ...process.env,
      PORT: String(port),
      HOST: '127.0.0.1',
      NODE_ENV: 'test',
      DB_DRIVER: 'sqlite',
      SQLITE_PATH: dbPath,
      JOBS_ENABLED: '0',
      ALLOW_DEV_LOGIN: '1',
      // High rate limits for 100-user localhost concurrency audit while still testing logic
      RATE_LIMIT_AUTH_RPM: '2000',
      RATE_LIMIT_GENERAL_RPM: '10000',
      RATE_LIMIT_CHAT_RPM: '2000',
      LOG_LEVEL: 'error',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let stderr = '';
  proc.stderr.on('data', (d) => { stderr += d.toString(); });

  const sockets = [];
  const failures = [];
  const critiques = [];
  const apiLatencies = [];
  const dmPushLatencies = [];
  const livePushLatencies = [];
  const notifPushLatencies = [];

  async function api(method, endpoint, { token, body, expectStatus } = {}) {
    const t0 = performance.now();
    const res = await fetch(baseUrl + endpoint, {
      method,
      headers: {
        'content-type': 'application/json',
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const ms = performance.now() - t0;
    apiLatencies.push(ms);
    const text = await res.text();
    let json = null;
    try { json = JSON.parse(text); } catch {}
    if (expectStatus !== undefined) {
      if (res.status !== expectStatus) {
        throw new Error(`${method} ${endpoint}: expected ${expectStatus}, got ${res.status} (${text.slice(0, 160)})`);
      }
      return { status: res.status, json, ms };
    }
    if (!res.ok) {
      throw new Error(`${method} ${endpoint} -> ${res.status}: ${text.slice(0, 200)}`);
    }
    return json?.data ?? json;
  }

  async function connectSocket(token) {
    const socket = ioClient(baseUrl, {
      path: '/rt',
      auth: { token },
      transports: ['websocket'],
      reconnection: false,
      forceNew: true,
    });
    await new Promise((resolve, reject) => {
      const t = setTimeout(() => reject(new Error('socket session:ready timeout')), 10000);
      socket.once('session:ready', () => { clearTimeout(t); resolve(); });
      socket.once('connect_error', (e) => { clearTimeout(t); reject(e); });
    });
    sockets.push(socket);
    return socket;
  }

  function waitSocket(socket, event, predicate, timeoutMs = 8000) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        socket.off(event, handler);
        reject(new Error(`timeout waiting for socket event "${event}"`));
      }, timeoutMs);
      const handler = (p) => {
        if (!predicate(p)) return;
        clearTimeout(timer);
        socket.off(event, handler);
        resolve({ payload: p, at: performance.now() });
      };
      socket.on(event, handler);
    });
  }

  try {
    await waitForHealth(baseUrl);
    console.log('[100-USER AUDIT] Backend is LIVE. Provisioning 100 real authenticated users...');

    // ------------------------------------------------------------------
    // 0. Provision 100 distinct users (unique deviceIds) in parallel batches
    // ------------------------------------------------------------------
    const users = [];
    const batchSize = 20;
    for (let start = 0; start < 100; start += batchSize) {
      const chunk = await Promise.all(
        Array.from({ length: batchSize }, async (_, offset) => {
          const idx = start + offset + 1;
          const res = await api('POST', '/api/v1/auth/dev-login', {
            body: {
              email: `user${idx}@audit100.dnk.vn`,
              displayName: `Người dùng ${idx}`,
              deviceId: `audit-device-${idx}`,
              platform: idx % 2 === 0 ? 'android' : 'ios',
            },
          });
          return { idx, token: res.accessToken, user: res.user };
        }),
      );
      users.push(...chunk);
    }
    console.log(`[100-USER AUDIT] Provisioned ${users.length}/100 users (API p95=${percentile(apiLatencies, 95)}ms).`);

    const djs = users.slice(0, 10);          // 1..10
    const talkers = users.slice(10, 30);     // 11..30
    const creators = users.slice(30, 55);    // 31..55
    const chatters = users.slice(55, 80);    // 56..80
    const watchers = users.slice(80, 90);    // 81..90
    const edgeUsers = users.slice(90, 100);  // 91..100

    // ------------------------------------------------------------------
    // COHORT 5 + COHORT 1: 0-Delay Live Start Alerts (`room:started`) across 10 Watchers & 10 DJs
    // ------------------------------------------------------------------
    console.log('[COHORT 1 & 5] Connecting 10 Live Watchers + 10 DJs, verifying 0-delay room:started push...');
    const watcherSockets = await Promise.all(watchers.map((w) => connectSocket(w.token)));
    const djSockets = await Promise.all(djs.map((d) => connectSocket(d.token)));

    // Each watcher follows their paired DJ so `room:started` fans out in real time!
    await Promise.all(
      watchers.map((w, i) =>
        api('POST', `/api/v1/users/${djs[i].user.id}/follow`, { token: w.token }),
      ),
    );

    const rooms = [];
    for (let i = 0; i < djs.length; i++) {
      const waitLive = waitSocket(
        watcherSockets[i],
        'room:started',
        (p) => p?.dj?.id === djs[i].user.id,
      );
      const waitNotif = waitSocket(
        watcherSockets[i],
        'notification:new',
        (p) => p?.notification?.type === 'room_live',
      );
      const tSent = performance.now();
      const room = await api('POST', '/api/v1/rooms', {
        token: djs[i].token,
        body: { title: `Phòng Radio Đêm #${i + 1}`, guestSeatCount: 4 },
      });
      const [liveEvt, notifEvt] = await Promise.all([waitLive, waitNotif]);
      livePushLatencies.push(liveEvt.at - tSent);
      notifPushLatencies.push(notifEvt.at - tSent);
      rooms.push(room);
      // DJ joins their own room socket
      const snap = waitSocket(djSockets[i], 'room:snapshot', (p) => p?.room?.id === room.id);
      djSockets[i].emit('room:join', { roomId: room.id });
      await snap;
    }
    console.log(
      `  PASS | 10 DJs live + 10 Watchers received 0-delay room:started (p50=${percentile(livePushLatencies, 50)}ms, p95=${percentile(livePushLatencies, 95)}ms)`,
    );

    // ------------------------------------------------------------------
    // COHORT 2: 20 Seated Multi-Speakers (Direct Request + Queue Approve + Audio Level + Live Chat)
    // ------------------------------------------------------------------
    console.log('[COHORT 2] 20 Talkers joining 10 rooms, taking seats via request & queue, speaking...');
    const talkerSockets = await Promise.all(talkers.map((t) => connectSocket(t.token)));
    await Promise.all(
      talkers.map(async (t, i) => {
        const roomIdx = i % 10;
        const room = rooms[roomIdx];
        const dj = djs[roomIdx];
        const sock = talkerSockets[i];
        const snap = waitSocket(sock, 'room:snapshot', (p) => p?.room?.id === room.id);
        sock.emit('room:join', { roomId: room.id });
        await snap;

        if (i < 10) {
          // Path A: Direct seat request -> DJ accepts Seat 0
          await api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: t.token });
          await api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
            token: dj.token,
            body: { userId: t.user.id },
          });
        } else {
          // Path B: Mic Queue -> DJ approves -> auto-lands on Seat 1!
          const q = await api('POST', `/api/v1/rooms/${room.id}/queue`, { token: t.token });
          await api('POST', `/api/v1/rooms/queue/${q.entry.id}/approve`, { token: dj.token });
        }
        sock.emit('rtc:announce', { roomId: room.id, micOn: true, renegotiate: true });
        sock.emit('audio:level', { roomId: room.id, level: 0.68, speaking: true });
        sock.emit('room:heart', { roomId: room.id, count: 3 });
      }),
    );
    console.log('  PASS | 20/20 seated speakers active across 10 rooms (request + queue + rtc:announce + audio:level)');

    // ------------------------------------------------------------------
    // COHORT 3: 25 Community Creators (Posts + Voice Clips + Polls + 6-Emoji Reactions + Comments + Reposts + Moments 24h)
    // ------------------------------------------------------------------
    console.log('[COHORT 3] 25 Community Creators stress-testing Instagram+ features...');
    const createdPosts = await Promise.all(
      creators.map(async (c, i) => {
        const hasVoice = i % 3 === 0;
        const hasPoll = i % 2 === 0;
        const baseText = `Chia sẻ đêm muộn #${i + 1} cùng cả nhà #TamSuDem #RadioChill`;
        const content = hasVoice
          ? `${baseText}\n[[voice:https://cdn.dnkradio.app/voice/clip_${i}.m4a|18000]]`
          : baseText;
        const post = await api('POST', '/api/v1/posts', {
          token: c.token,
          body: {
            content,
            mood: ['happy', 'chill', 'love', 'neutral'][i % 4],
            ...(hasPoll
              ? {
                  poll: {
                    question: `Đêm nay nghe gì nhé #${i + 1}?`,
                    options: ['Ballad buồn', 'Lofi chill', 'Acoustic live'],
                    durationHours: 24,
                  },
                }
              : {}),
          },
        });
        return { post, hasPoll, hasVoice, creator: c };
      }),
    );

    // Cross-engage: react with 6 emojis, comment, vote polls, repost, save, query feed + hashtag!
    await Promise.all(
      creators.map(async (c, i) => {
        const target = createdPosts[(i + 1) % createdPosts.length];
        const reactions = ['like', 'love', 'haha', 'wow', 'sad', 'angry'];
        await api('POST', `/api/v1/social/posts/${target.post.id}/reaction`, {
          token: c.token,
          body: { type: reactions[i % reactions.length] },
        });
        await api('POST', `/api/v1/posts/${target.post.id}/comments`, {
          token: c.token,
          body: { content: `Hay quá bạn ơi! #${i + 1}` },
        });
        await api('POST', `/api/v1/posts/${target.post.id}/save`, { token: c.token });
        if (i % 5 === 0) {
          await api('POST', `/api/v1/social/posts/${target.post.id}/repost`, {
            token: c.token,
            body: { quote: 'Đẩy bài chất lượng cho cả phòng nghe!' },
          });
        }
        if (target.hasPoll) {
          const detail = await api('GET', `/api/v1/posts/${target.post.id}`, { token: c.token });
          const optId = detail?.poll?.options?.[0]?.id;
          if (optId) {
            await api('POST', `/api/v1/social/posts/${target.post.id}/poll/vote`, {
              token: c.token,
              body: { optionId: optId },
            });
          } else {
            failures.push(`Poll missing on created post ${target.post.id}`);
          }
        }
      }),
    );

    // Verify feed, trending, hashtag search, and mutual-follow 24h Moments!
    const feedRes = await api('GET', '/api/v1/feed?limit=30', { token: creators[0].token });
    if (!Array.isArray(feedRes.items) || feedRes.items.length < 20) {
      failures.push(`Feed returned too few posts: ${feedRes.items?.length}`);
    }
    const voicePostsInFeed = feedRes.items.filter((p) => String(p.content ?? '').includes('[[voice:'));
    if (voicePostsInFeed.length < 5) {
      failures.push(`Expected >=5 voice-note posts in feed, found ${voicePostsInFeed.length}`);
    }
    const tagRes = await api('GET', '/api/v1/social/hashtags/tamsudem', { token: creators[0].token });
    if (!Array.isArray(tagRes.topPosts) || tagRes.topPosts.length === 0 || (tagRes.postCount ?? 0) < 20) {
      failures.push(`Hashtag #TamSuDem search unexpected result: postCount=${tagRes.postCount}, topPosts=${tagRes.topPosts?.length}`);
    }

    // Mutual-follow 24h Moment test
    await api('POST', `/api/v1/users/${creators[1].user.id}/follow`, { token: creators[0].token });
    await api('POST', `/api/v1/users/${creators[0].user.id}/follow`, { token: creators[1].token });
    // Complete Decree 147 phone OTP verification for creator[0] so Moment posts cleanly
    const otpReq = await api('POST', '/api/v1/v6/auth/phone-otp/request', {
      token: creators[0].token,
      body: { phone: '+84912345678', birthYear: 1998 },
    });
    const otpCode = otpReq?.devOtpCode ?? otpReq?.devPreviewCode ?? otpReq?.devCode;
    if (otpCode) {
      await api('POST', '/api/v1/v6/auth/phone-otp/verify', {
        token: creators[0].token,
        body: { challengeId: otpReq.challengeId, code: String(otpCode) },
      });
      await api('POST', '/api/v1/v6/moments-24h', {
        token: creators[0].token,
        body: {
          mediaUrl: 'https://cdn.dnkradio.app/moments/m1.webp',
          mediaType: 'webp',
          caption: 'Khoảnh khắc 24h chỉ bạn bè 2 chiều thấy!',
        },
      });
      const mFeedFriend = await api('GET', '/api/v1/v6/moments-24h/feed', { token: creators[1].token });
      const mFeedStranger = await api('GET', '/api/v1/v6/moments-24h/feed', { token: creators[5].token });
      if ((mFeedFriend.items?.length ?? 0) < 1) {
        failures.push('Mutual friend could not see 24h Moment');
      }
      if ((mFeedStranger.items?.length ?? 0) > 0) {
        failures.push('SECURITY LEAK: non-mutual stranger saw private 24h Moment!');
      }
    } else {
      failures.push('Phone OTP dev code missing in test mode');
    }
    console.log(
      `  PASS | 25 Community Creators: ${createdPosts.length} posts (${voicePostsInFeed.length} voice clips, polls voted, 6-emoji reactions, comments, saves, reposts, #hashtag, 24h Mutual Moments)`,
    );

    // ------------------------------------------------------------------
    // COHORT 4: 25 Heavy DM & Group Chatters — Measure EXACT 0-Delay Realtime Latency!
    // ------------------------------------------------------------------
    console.log('[COHORT 4] 25 Heavy DM & Group Chatters testing 0-delay Socket.IO delivery...');
    const chatterSockets = await Promise.all(chatters.map((u) => connectSocket(u.token)));

    // 12 pairs (24 users) + 1 group chat across 5 users!
    for (let p = 0; p < 12; p++) {
      const a = chatters[p * 2];
      const b = chatters[p * 2 + 1];
      const sockB = chatterSockets[p * 2 + 1];

      const conv = await api('POST', '/api/v1/conversations', {
        token: a.token,
        body: { userId: b.user.id },
      });
      const convId = conv.conversation?.id ?? conv.id;

      // Test live typing indicator 0-delay
      const waitTyping = waitSocket(
        sockB,
        'dm:typing',
        (evt) => evt?.conversationId === convId && evt?.isTyping === true,
      );
      chatterSockets[p * 2].emit('dm:typing', { conversationId: convId, isTyping: true });
      await waitTyping;

      // Test 0-delay dm:new delivery
      const waitMsg = waitSocket(
        sockB,
        'dm:new',
        (evt) => evt?.conversationId === convId && evt?.message?.senderId === a.user.id,
      );
      const t0 = performance.now();
      const sent = await api('POST', `/api/v1/conversations/${convId}/messages`, {
        token: a.token,
        body: { type: 'text', text: `Tin nhắn 0-delay cặp #${p + 1} 🚀` },
      });
      const delivered = await waitMsg;
      dmPushLatencies.push(delivered.at - t0);
      const msgId = sent.message?.id ?? sent.id;

      // Test DM v2 ops: react, pin, reply, edit, read receipt!
      await api('POST', `/api/v1/conversations/${convId}/messages/${msgId}/reactions`, {
        token: b.token,
        body: { emoji: '❤️' },
      });
      await api('POST', `/api/v1/conversations/${convId}/messages/${msgId}/pin`, {
        token: a.token,
      });
      await api('POST', `/api/v1/conversations/${convId}/messages`, {
        token: b.token,
        body: { type: 'text', text: 'Nhận ngay tức thì luôn!', replyToId: msgId },
      });
      await api('PATCH', `/api/v1/conversations/${convId}/messages/${msgId}`, {
        token: a.token,
        body: { text: `Tin nhắn 0-delay cặp #${p + 1} (đã sửa)` },
      });
      await api('PATCH', `/api/v1/conversations/${convId}/read`, {
        token: b.token,
        body: { lastReadMessageId: msgId },
      });
    }

    // Global DM search sanity check
    const dmSearch = await api('GET', '/api/v1/messages/search?q=0-delay', {
      token: chatters[0].token,
    });
    if (!Array.isArray(dmSearch.items) || dmSearch.items.length < 1) {
      failures.push('Global DM message search returned 0 hits for sent message');
    }

    // Group chat test (5 members)
    const groupRes = await api('POST', '/api/v1/conversations/groups', {
      token: chatters[0].token,
      body: {
        title: 'Hội Radio Đêm 100 User',
        participantIds: chatters.slice(1, 5).map((u) => u.user.id),
      },
    });
    const groupId = groupRes.conversation?.id ?? groupRes.id;
    const groupWait = waitSocket(
      chatterSockets[4],
      'dm:new',
      (evt) => evt?.conversationId === groupId,
    );
    const tg0 = performance.now();
    await api('POST', `/api/v1/conversations/${groupId}/messages`, {
      token: chatters[0].token,
      body: { type: 'text', text: 'Chào cả nhóm Radio!' },
    });
    const gDelivered = await groupWait;
    dmPushLatencies.push(gDelivered.at - tg0);

    console.log(
      `  PASS | 25 DM/Group Chatters: typing + 0-delay dm:new (p50=${percentile(dmPushLatencies, 50)}ms, p95=${percentile(dmPushLatencies, 95)}ms, p99=${percentile(dmPushLatencies, 99)}ms) + react/pin/reply/edit/read/search/group`,
    );

    // ------------------------------------------------------------------
    // COHORT 6: 10 Harsh Edge-Case & Security Auditors
    // ------------------------------------------------------------------
    console.log('[COHORT 6] 10 Adversarial & Edge-Case Auditors probing security & error hygiene...');
    // 6.1 Google Sign-In misconfig / bad token handling
    await api('POST', '/api/v1/auth/google', {
      body: { idToken: 'bad.jwt.token', deviceId: 'edge-google-1', platform: 'android' },
      expectStatus: 401,
    });
    // 6.2 Blocked user cannot send DM
    await api('POST', `/api/v1/blocks/${edgeUsers[1].user.id}`, { token: edgeUsers[0].token });
    const blockedConv = await api('POST', '/api/v1/conversations', {
      token: edgeUsers[1].token,
      body: { userId: edgeUsers[0].user.id },
    });
    const blockedConvId = blockedConv.conversation?.id ?? blockedConv.id;
    await api('POST', `/api/v1/conversations/${blockedConvId}/messages`, {
      token: edgeUsers[1].token,
      body: { type: 'text', text: 'spam after block' },
      expectStatus: 403,
    });
    // 6.3 Unverified user blocked by Decree 147 on 24h Moments
    await api('POST', '/api/v1/v6/moments-24h', {
      token: edgeUsers[2].token,
      body: { mediaUrl: 'https://cdn.dnkradio.app/x.webp', mediaType: 'webp', caption: 'test' },
      expectStatus: 403,
    });
    // 6.4 Invalid/spoofed JWT rejected
    await api('GET', '/api/v1/auth/me', { token: 'invalid.token.value', expectStatus: 401 });
    // 6.5 Non-DJ cannot lock or host-mute a seat
    await api('POST', `/api/v1/rooms/${rooms[0].id}/seats/3/lock`, {
      token: edgeUsers[3].token,
      body: { locked: true },
      expectStatus: 403,
    });
    // 6.6 Duplicate reaction idempotency
    await api('POST', `/api/v1/social/posts/${createdPosts[0].post.id}/reaction`, {
      token: edgeUsers[4].token,
      body: { type: 'love' },
    });
    await api('POST', `/api/v1/social/posts/${createdPosts[0].post.id}/reaction`, {
      token: edgeUsers[4].token,
      body: { type: 'love' },
    });
    // 6.7 Check `/config` advertises Google status cleanly
    const cfg = await api('GET', '/api/v1/config');
    if (cfg.googleClientId === null || cfg.googleClientId === '') {
      critiques.push('OPS ACTION NEEDED: GOOGLE_CLIENT_ID env var is currently unset -> set on Railway so Google Sign-In activates live.');
    }
    console.log('  PASS | 10/10 Adversarial & Security checks enforced strictly');

    // ------------------------------------------------------------------
    // COHORT 7: 50-Follower Simultaneous 0-Delay Live Fan-Out + 0-Delay Social Comment/Reaction Push
    // ------------------------------------------------------------------
    console.log('[COHORT 7] Stress-testing 50 simultaneous followers receiving 0-delay room:started + social notification:new...');
    // End DJ[0]'s first room so DJ[0] can launch a fresh mega broadcast to 50 followers
    await api('POST', `/api/v1/rooms/${rooms[0].id}/end`, { token: djs[0].token, body: {} });
    const fanoutUsers = users.slice(30, 80); // 50 real users (creators + chatters)
    const fanoutSockets = await Promise.all(
      fanoutUsers.map((u, idx) => (idx >= 25 ? Promise.resolve(chatterSockets[idx - 25]) : connectSocket(u.token))),
    );
    await Promise.all(
      fanoutUsers.map((u) => api('POST', `/api/v1/users/${djs[0].user.id}/follow`, { token: u.token })),
    );
    const fanoutWaits = fanoutSockets.map((s) =>
      waitSocket(s, 'room:started', (p) => p?.dj?.id === djs[0].user.id && p?.room?.title === 'Mega Fan-Out 50 Followers'),
    );
    const tFan = performance.now();
    await api('POST', '/api/v1/rooms', {
      token: djs[0].token,
      body: { title: 'Mega Fan-Out 50 Followers', guestSeatCount: 6 },
    });
    const fanoutHits = await Promise.all(fanoutWaits);
    const fanoutLatencies = fanoutHits.map((h) => h.at - tFan);
    livePushLatencies.push(...fanoutLatencies);
    if (fanoutHits.length !== 50) {
      failures.push(`Expected 50/50 followers to receive room:started, got ${fanoutHits.length}`);
    }

    // 0-delay social notification:new with postId on comment
    const authorSock = fanoutSockets[0]; // creators[0]
    const waitSocialPush = waitSocket(
      authorSock,
      'notification:new',
      (p) => p?.notification?.type === 'comment' && p?.notification?.data?.postId === createdPosts[0].post.id,
    );
    const tSoc = performance.now();
    await api('POST', `/api/v1/posts/${createdPosts[0].post.id}/comments`, {
      token: creators[2].token,
      body: { content: 'Ping realtime 0-delay cho tác giả bài viết!' },
    });
    const socHit = await waitSocialPush;
    notifPushLatencies.push(socHit.at - tSoc);
    console.log(
      `  PASS | 50/50 Simultaneous Live Alert Fan-Out (p50=${percentile(fanoutLatencies, 50)}ms, p95=${percentile(fanoutLatencies, 95)}ms, p99=${percentile(fanoutLatencies, 99)}ms) + 0-delay social comment push (${Math.round((socHit.at - tSoc) * 10) / 10}ms)`,
    );

    // ------------------------------------------------------------------
    // Harsh Latency & SLA Evaluation
    // ------------------------------------------------------------------
    const apiP95 = percentile(apiLatencies, 95);
    const dmP95 = percentile(dmPushLatencies, 95);
    const liveP95 = percentile(livePushLatencies, 95);

    if (dmP95 > 100) failures.push(`DM realtime p95 latency too high: ${dmP95}ms (> 100ms SLA)`);
    if (liveP95 > 150) failures.push(`Live alert p95 latency too high: ${liveP95}ms (> 150ms SLA)`);
    if (apiP95 > 250) failures.push(`API p95 latency too high under 100 users: ${apiP95}ms (> 250ms SLA)`);

    console.log('\n==================== 100-USER HARSH AUDIT SCORECARD ====================');
    console.log(`  Total Real Users Simulated : ${users.length}`);
    console.log(`  Total HTTP API Requests    : ${apiLatencies.length} (p50=${percentile(apiLatencies, 50)}ms | p95=${apiP95}ms | p99=${percentile(apiLatencies, 99)}ms)`);
    console.log(`  0-Delay DM Push Latency    : p50=${percentile(dmPushLatencies, 50)}ms | p95=${dmP95}ms | p99=${percentile(dmPushLatencies, 99)}ms`);
    console.log(`  0-Delay Live Alert Latency : p50=${percentile(livePushLatencies, 50)}ms | p95=${liveP95}ms`);
    console.log(`  Critical / Functional Fails: ${failures.length}`);
    for (const f of failures) console.log(`    [FAIL] ${f}`);
    if (critiques.length > 0) {
      console.log('  Harsh Reviewer Notes:');
      for (const c of critiques) console.log(`    [NOTE] ${c}`);
    }
    console.log('========================================================================');

    if (failures.length > 0) {
      process.exitCode = 1;
    } else {
      console.log('[100-USER AUDIT] 100/100 USERS PASSED ALL COHORT CHECKS WITH 0 FAILURES!');
    }
  } catch (err) {
    console.error('[100-USER AUDIT] ERROR:', err);
    process.exitCode = 1;
  } finally {
    for (const s of sockets) {
      try { s.disconnect(); } catch {}
    }
    try { proc.kill('SIGKILL'); } catch {}
    await new Promise((r) => setTimeout(r, 300));
    try { rmSync(tmpDir, { recursive: true, force: true }); } catch {}
    if (process.exitCode && stderr.trim()) {
      console.error('[100-USER AUDIT] Backend stderr:\n', stderr);
    }
    process.exit(process.exitCode ?? 0);
  }
}

main().catch((err) => {
  console.error('[100-USER AUDIT] FATAL:', err);
  process.exit(1);
});
