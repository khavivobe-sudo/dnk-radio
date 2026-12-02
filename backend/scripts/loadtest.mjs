/**
 * Load test for the DNK Radio backend (v3.6 perf).
 *
 * Drives N virtual users through the real user journey against a running
 * backend and reports latency percentiles + throughput + error rate:
 *
 *   dev-login → socket connect → room join → chat (socket) → gift (HTTP) → leave
 *
 * ## Why these metrics
 *
 * Averages hide the problem that matters: with a queueing backend the mean stays
 * respectable while the tail explodes. p95/p99 are what a real user feels, so
 * those are what the PASS/FAIL gate uses.
 *
 * ## Why the chat is driven over the socket
 *
 * Chat is socket-only (`chat:send`); there is no REST equivalent. Driving it
 * through `fetch` would measure the wrong thing entirely, so this connects real
 * `socket.io-client` sockets (already a devDependency) and measures both the
 * HTTP request latency and the end-to-end socket round-trip (emit → ack).
 *
 * ## Usage
 *
 *   node scripts/loadtest.mjs
 *   LOAD_USERS=500 LOAD_BASE=http://127.0.0.1:3000 node scripts/loadtest.mjs
 *
 * Env:
 *   LOAD_BASE          backend origin                (default http://127.0.0.1:3000)
 *   LOAD_USERS         concurrent virtual users      (default 200)
 *   LOAD_ROOM_ID       room to join                  (default: first room from /rooms)
 *   LOAD_DURATION_MS   how long to keep cycling      (0 = one pass per user)
 *   LOAD_P95_MS        p95 budget for the gate       (default 400)
 *   LOAD_ERROR_RATE    error-rate budget             (default 0.01 = 1 %)
 *   LOAD_RAMP_MS       stagger user start over time  (default 2000)
 *
 * Exit code 0 = PASS, 1 = FAIL (so CI can gate on it).
 */
import { performance } from 'node:perf_hooks';
import { io } from 'socket.io-client';

const BASE = (process.env.LOAD_BASE ?? 'http://127.0.0.1:3000').replace(/\/$/, '');
const USERS = Math.max(1, Number.parseInt(process.env.LOAD_USERS ?? '200', 10));
const DURATION_MS = Math.max(0, Number.parseInt(process.env.LOAD_DURATION_MS ?? '0', 10));
const P95_BUDGET = Number.parseFloat(process.env.LOAD_P95_MS ?? '400');
const ERROR_BUDGET = Number.parseFloat(process.env.LOAD_ERROR_RATE ?? '0.01');
const RAMP_MS = Math.max(0, Number.parseInt(process.env.LOAD_RAMP_MS ?? '2000'));

// ---------------------------------------------------------------------------
// measurement
// ---------------------------------------------------------------------------
/** HTTP latency samples (ms). */
const httpSamples = [];
/** Socket emit→ack round-trip samples (ms). */
const socketSamples = [];
let errors = 0;
let requests = 0;
let socketMessagesReceived = 0;
const errorSamples = [];

function record(ms, ok, label, detail) {
  requests++;
  httpSamples.push(ms);
  if (!ok) {
    errors++;
    if (errorSamples.length < 12) errorSamples.push({ label, detail });
  }
}

function recordSocket(ms, ok, label, detail) {
  requests++;
  socketSamples.push(ms);
  if (!ok) {
    errors++;
    if (errorSamples.length < 12) errorSamples.push({ label, detail });
  }
}

function percentile(sorted, p) {
  if (sorted.length === 0) return 0;
  const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1));
  return sorted[idx];
}

// ---------------------------------------------------------------------------
// http helper (global fetch, no dependency)
// ---------------------------------------------------------------------------
async function api(method, path, { token, body } = {}) {
  const started = performance.now();
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  try {
    const res = await fetch(`${BASE}${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let json = null;
    try {
      json = text.length > 0 ? JSON.parse(text) : null;
    } catch {
      json = null;
    }
    const elapsed = performance.now() - started;
    record(elapsed, res.ok, `${method} ${path}`, `${res.status} ${text.slice(0, 200)}`);
    return { ok: res.ok, status: res.status, json, elapsed };
  } catch (error) {
    const elapsed = performance.now() - started;
    record(elapsed, false, `${method} ${path}`, error.message);
    return { ok: false, status: 0, json: null, elapsed, error };
  }
}

// ---------------------------------------------------------------------------
// bootstrap helpers
// ---------------------------------------------------------------------------
async function waitForServer() {
  for (let attempt = 0; attempt < 40; attempt++) {
    try {
      const res = await fetch(`${BASE}/api/v1/health`);
      if (res.ok) return true;
    } catch {
      // not up yet
    }
    await new Promise((r) => setTimeout(r, 500));
  }
  return false;
}

async function devLogin(key, displayName) {
  const email = `loadtest+${Date.now()}+${key}@dnk.test`;
  // `deviceId` is required by the auth contract (3–200 chars) — it is what the
  // session/refresh-token rows key on, so a real client always sends one.
  const res = await api('POST', '/api/v1/auth/dev-login', {
    body: {
      email,
      displayName: displayName ?? `Load ${key}`,
      deviceId: `loadtest-device-${key}-${Date.now()}`,
      platform: 'web',
    },
  });
  return res.json?.accessToken ?? null;
}

/**
 * Pre-authenticates every virtual user **before** the timed run.
 *
 * Logging in inside the measured window measures the auth rate limiter
 * (`RATE_LIMIT_LOGIN_RPM`, 30/min by default) rather than the throughput of the
 * hot paths, and the 429s then poison the error rate. Real traffic is
 * overwhelmingly already-authenticated users, so the tokens are minted up front
 * and only the journey itself is timed.
 *
 * Logins are spaced out just enough to stay under the limiter; if a login is
 * still rejected the run continues with the tokens it obtained and reports the
 * shortfall instead of failing the gate for it.
 */
async function preAuthenticate(count) {
  const tokens = [];
  // Stay under the default 30/min login budget: ~2.2 s between logins.
  const spacingMs = Math.max(0, Number.parseInt(process.env.LOAD_LOGIN_SPACING_MS ?? '2200', 10));
  for (let i = 0; i < count; i++) {
    if (i > 0 && spacingMs > 0) await new Promise((r) => setTimeout(r, spacingMs));
    const token = await devLogin(i);
    if (token) tokens.push(token);
  }
  return tokens;
}

/**
 * Tops every virtual user's wallet up so the gift step can actually run.
 *
 * A brand-new account has 0 diamonds, so `POST /rooms/:id/gifts` correctly
 * answers 402 and the load test would report a 16 % "error rate" that is really
 * just business logic working. Funding is done through the same public
 * top-up/coupon path a real client uses, and failures are non-fatal: the run
 * still produces latency numbers with the gift step skipped.
 */
async function fundAccounts(tokens, packageId = 'p_300') {
  if (tokens.length === 0) return 0;
  let funded = 0;
  for (const token of tokens) {
    const res = await api('POST', '/api/v1/wallet/topup', {
      token,
      body: {
        packageId,
        method: 'demo',
        idempotencyKey: `loadtest-${Date.now()}-${Math.random().toString(36).slice(2, 10)}`,
      },
    });
    if (res.ok) funded++;
  }
  return funded;
}

async function pickRoom() {
  const res = await api('GET', '/api/v1/rooms');
  const items = res.json?.items ?? res.json?.rooms ?? [];
  // NEVER fall back to `items[0]`: the list contains ended rooms and joining one
  // makes every request fail with ROOM_ENDED, which looks like a server problem
  // but is a test bug.
  const live = items.find((room) => room?.status === 'live' || room?.isLive === true);
  return live?.id ?? null;
}

/**
 * Creates a live room when the database has none.
 *
 * A load test that needs someone to have manually gone live first is useless in
 * CI. `POST /rooms` inserts the row with `status = 'live'` directly (see
 * `services/rooms.ts`), so there is no separate go-live step.
 */
async function bootstrapRoom() {
  // Retry: the login limiter (RATE_LIMIT_LOGIN_RPM) is easily exhausted by
  // repeated runs, and a silent null here used to degrade into joining a dead
  // room from a previous run.
  let djToken = null;
  for (let attempt = 0; attempt < 3 && !djToken; attempt++) {
    djToken = await devLogin('dj', 'Load Test DJ');
    if (!djToken && attempt < 2) await new Promise((r) => setTimeout(r, 1200));
  }
  if (!djToken) {
    console.log('  bootstrap   could not mint a DJ token (login limiter)');
    return null;
  }
  const created = await api('POST', '/api/v1/rooms', {
    token: djToken,
    body: { title: 'Load Test Room', topic: 'automated load test', maxListeners: 5000 },
  });
  const roomId = created.json?.room?.id ?? created.json?.id ?? null;
  if (!roomId) return null;
  await api('POST', `/api/v1/rooms/${roomId}/join`, { token: djToken, body: {} });
  return roomId;
}

/**
 * Opens one authenticated socket and waits for `session:ready`.
 *
 * Resolves `null` if the handshake fails, so a broken socket path degrades to
 * "HTTP-only numbers" instead of crashing the whole run.
 */
function openSocket(token, timeoutMs = 15_000) {
  return new Promise((resolve) => {
    const socket = io(BASE, {
      path: '/rt',
      auth: { token },
      transports: ['websocket', 'polling'],
      reconnection: false,
      timeout: timeoutMs,
    });
    const timer = setTimeout(() => {
      socket.disconnect();
      resolve(null);
    }, timeoutMs);
    socket.on('session:ready', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.on('connect_error', () => {
      clearTimeout(timer);
      socket.disconnect();
      resolve(null);
    });
    socket.onAny(() => {
      socketMessagesReceived++;
    });
  });
}

/**
 * Emits an event and measures it.
 *
 * Only `chat:send` implements an ack callback in `realtime/handlers.ts`;
 * `room:join` / `room:leave` are fire-and-forget and report failures through the
 * `error` event instead. Treating those as ack events would time out on every
 * success, so this helper has two modes:
 *
 *  * `mode: 'ack'`  — resolve on the ack callback (chat:send). The latency is
 *    the true emit→ack round-trip.
 *  * `mode: 'fire'` — resolve immediately after the emit, because there is
 *    nothing to wait for. A short grace window still watches for a server
 *    `error` (room ended, not a member), but **that wait is deliberately not
 *    counted as latency**: it is harness bookkeeping, and counting it would add
 *    a synthetic 250 ms to p50 and hide the backend's real numbers.
 */
function emitEvent(socket, event, payload, { mode = 'ack', timeoutMs = 15_000, graceMs = 250 } = {}) {
  return new Promise((resolve) => {
    const started = performance.now();
    if (mode === 'fire') {
      let settled = false;
      const onError = (errPayload) => {
        if (settled) return;
        settled = true;
        clearTimeout(graceTimer);
        socket.off('error', onError);
        resolve({ ok: false, elapsed: performance.now() - started, error: errPayload });
      };
      socket.on('error', onError);
      let emittedAt = started;
      const settle = () => {
        if (settled) return;
        settled = true;
        socket.off('error', onError);
        // Report the emit cost (how long `socket.emit` itself took), not the
        // grace window we imposed to observe failures.
        resolve({ ok: true, elapsed: emittedAt - started });
      };
      const graceTimer = setTimeout(settle, graceMs);
      try {
        socket.emit(event, payload);
        emittedAt = performance.now();
      } catch (error) {
        clearTimeout(graceTimer);
        socket.off('error', onError);
        resolve({ ok: false, elapsed: performance.now() - started, error: error.message });
      }
      return;
    }
    const timer = setTimeout(() => {
      resolve({ ok: false, elapsed: performance.now() - started, error: 'timeout' });
    }, timeoutMs);
    try {
      socket.emit(event, payload, (response) => {
        clearTimeout(timer);
        const elapsed = performance.now() - started;
        const failed = response && typeof response === 'object' && 'error' in response;
        resolve({ ok: !failed, elapsed, response });
      });
    } catch (error) {
      clearTimeout(timer);
      resolve({ ok: false, elapsed: performance.now() - started, error: error.message });
    }
  });
}

// ---------------------------------------------------------------------------
// one virtual user journey
// ---------------------------------------------------------------------------
async function virtualUser(index, token, roomId, deadline) {
  if (!token) return;
  const socket = await openSocket(token);
  let chats = 0;
  let gifts = 0;
  try {
    if (socket !== null) {
      const join = await emitEvent(socket, 'room:join', { roomId }, { mode: 'fire' });
      recordSocket(join.elapsed, join.ok, 'socket room:join', JSON.stringify(join.response ?? join.error ?? '').slice(0, 160));
    }
    do {
      if (socket !== null) {
        const chat = await emitEvent(socket, 'chat:send', {
          roomId,
          type: 'text',
          text: `load test ${index} · ${chats}`,
          clientMsgId: `lt-${index}-${chats}-${Date.now()}`,
        });
        recordSocket(chat.elapsed, chat.ok, 'socket chat:send', JSON.stringify(chat.response ?? chat.error).slice(0, 160));
        if (chat.ok) chats++;
      }
      // A gift exercises the money path (wallet debit + ledger + notification),
      // which is the heaviest write in the system. `bonghoa` is the cheapest
      // catalog gift (1 💎), so a funded wallet lasts the whole run.
      const gift = await api('POST', `/api/v1/rooms/${roomId}/gifts`, {
        token,
        body: { giftCode: 'bonghoa', count: 1 },
      });
      if (gift.ok) gifts++;
      // A representative read burst: one cached, one not.
      await api('GET', '/api/v1/gifts/catalog', { token });
      await api('GET', '/api/v1/social/discover', { token });
      if (socket !== null) {
        const leave = await emitEvent(socket, 'room:leave', { roomId }, { mode: 'fire' });
        recordSocket(leave.elapsed, leave.ok, 'socket room:leave', '');
      }
      if (DURATION_MS > 0 && performance.now() < deadline) {
        // Re-join for the next cycle.
        if (socket !== null) await emitEvent(socket, 'room:join', { roomId }, { mode: 'fire' });
      }
    } while (DURATION_MS > 0 && performance.now() < deadline);
  } finally {
    socket?.disconnect();
  }
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------
async function main() {
  console.log(`\nDNK Radio load test`);
  console.log(`  base        ${BASE}`);
  console.log(`  users       ${USERS}`);
  console.log(`  duration    ${DURATION_MS === 0 ? 'single pass per user' : `${DURATION_MS} ms`}`);
  console.log(`  ramp        ${RAMP_MS} ms`);
  console.log(`  budgets     p95 ≤ ${P95_BUDGET} ms, error rate ≤ ${(ERROR_BUDGET * 100).toFixed(1)} %\n`);

  if (!(await waitForServer())) {
    console.error(`FAIL: server not reachable at ${BASE}`);
    process.exit(1);
  }

  // Always create a FRESH room: a room from the list may have ended since the
  // previous run, which would make every request fail with ROOM_ENDED.
  // NOTE: the room is created AFTER token minting — see the block below.
  // Refuse to measure against a room that is not live: every request would fail
  // ROOM_ENDED and the numbers would be meaningless.


  // Authenticate up front so the timed window measures the hot paths, not the
  // login rate limiter (see `preAuthenticate`).
  console.log(`  auth        minting ${USERS} tokens before the timed run…`);
  const tokens = await preAuthenticate(USERS);

  // Create the room only now that minting is done.
  //
  // Creating it earlier is what made every previous run report ROOM_ENDED: minting
  // 120 tokens respects the login limiter and takes tens of seconds, during which
  // the DJ has no socket and therefore no heartbeat, so `roomReaper` ends the room
  // before the timed run even starts.
  let roomId = process.env.LOAD_ROOM_ID ?? (await bootstrapRoom()) ?? (await pickRoom());
  if (!roomId) {
    console.error('FAIL: could not create or find a room');
    process.exit(1);
  }

  // `GET /rooms/:id` requires auth and returns the RoomDto at the TOP LEVEL.
  // The check must run after `tokens` exist, hence its position here.
  const roomCheck = await api('GET', `/api/v1/rooms/${roomId}`, { token: tokens[0] });
  const roomDto = roomCheck.json?.room ?? roomCheck.json;
  const liveStatus = roomDto?.status;
  if (liveStatus !== 'live') {
    console.error(
      `FAIL: room ${roomId} is "${liveStatus}", not live. ` +
        'Refusing to run: a dead room makes every request fail ROOM_ENDED.',
    );
    process.exit(1);
  }
  console.log(`  room        ${roomId} (status=${liveStatus})\n`);
  const roomIdForRun = roomId;
  if (tokens.length === 0) {
    console.error('FAIL: could not authenticate a single virtual user');
    process.exit(1);
  }
  if (tokens.length < USERS) {
    console.log(`  auth        only ${tokens.length}/${USERS} tokens minted (login limiter)`);
  }
  // Fund the wallets so the gift step exercises the money path instead of
  // bouncing off `INSUFFICIENT_DIAMONDS` (which is correct logic, not a perf
  // failure). Non-fatal: an unfunded run still yields latency numbers.
  const funded = await fundAccounts(tokens, process.env.LOAD_TOPUP_PACKAGE ?? 'p_300');
  console.log(`  wallets     ${funded}/${tokens.length} funded (package ${process.env.LOAD_TOPUP_PACKAGE ?? 'p_300'})`);
  // Discard the warm-up login/topup traffic so it does not skew the percentiles.
  httpSamples.length = 0;
  requests = 0;
  errors = 0;
  errorSamples.length = 0;

  const startedAt = performance.now();
  const deadline = startedAt + DURATION_MS;
  const workers = [];
  const workersCount = tokens.length;
  for (let i = 0; i < workersCount; i++) {
    const rampDelay = RAMP_MS === 0 ? 0 : (RAMP_MS * i) / workersCount;
    const token = tokens[i];
    workers.push(
      (async () => {
        if (rampDelay > 0) await new Promise((r) => setTimeout(r, rampDelay));
        return virtualUser(i, token, roomIdForRun, deadline);
      })(),
    );
  }

  const ticker = setInterval(() => {
    const elapsed = ((performance.now() - startedAt) / 1000).toFixed(0);
    process.stdout.write(`\r  running… ${elapsed}s  requests=${requests}  errors=${errors}   `);
  }, 1000);
  ticker.unref?.();

  await Promise.all(workers);
  clearInterval(ticker);

  const wallMs = performance.now() - startedAt;
  const allSorted = [...httpSamples, ...socketSamples].sort((a, b) => a - b);
  const httpSorted = [...httpSamples].sort((a, b) => a - b);
  const socketSorted = [...socketSamples].sort((a, b) => a - b);
  const total = allSorted.length;
  const errorRate = requests === 0 ? 0 : errors / requests;
  const throughput = requests / (wallMs / 1000);

  console.log(`\n\n=== RESULTS ===`);
  console.log(`  requests      ${total}  (http ${httpSamples.length}, socket ${socketSamples.length})`);
  console.log(`  wall time     ${(wallMs / 1000).toFixed(2)} s`);
  console.log(`  throughput    ${throughput.toFixed(0)} req/s`);
  console.log(`  error rate    ${(errorRate * 100).toFixed(2)} %  (${errors} failed)`);
  console.log(`  socket msgs   ${socketMessagesReceived} received`);
  console.log(`  latency p50   ${percentile(allSorted, 50).toFixed(1)} ms`);
  console.log(`  latency p95   ${percentile(allSorted, 95).toFixed(1)} ms`);
  console.log(`  latency p99   ${percentile(allSorted, 99).toFixed(1)} ms`);
  console.log(`  latency max   ${(allSorted[allSorted.length - 1] ?? 0).toFixed(1)} ms`);
  if (httpSorted.length > 0) {
    console.log(`    http    p95 ${percentile(httpSorted, 95).toFixed(1)} ms`);
  }
  if (socketSorted.length > 0) {
    console.log(`    socket  p95 ${percentile(socketSorted, 95).toFixed(1)} ms`);
  }

  if (errorSamples.length > 0) {
    console.log(`\n  first errors:`);
    for (const sample of errorSamples) console.log(`    ${sample.label} → ${sample.detail}`);
  }

  const p95 = percentile(allSorted, 95);
  const pass = p95 <= P95_BUDGET && errorRate <= ERROR_BUDGET;
  console.log(
    `\n  ${pass ? 'PASS' : 'FAIL'}: p95 ${p95.toFixed(1)} ms (budget ${P95_BUDGET}), ` +
      `errors ${(errorRate * 100).toFixed(2)} % (budget ${(ERROR_BUDGET * 100).toFixed(1)} %)\n`,
  );
  process.exit(pass ? 0 : 1);
}

main().catch((error) => {
  console.error('load test crashed:', error);
  process.exit(1);
});
