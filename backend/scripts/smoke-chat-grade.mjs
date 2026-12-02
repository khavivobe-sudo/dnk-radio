// Live end-to-end smoke test for the v3.5.0 chat-grade endpoints.
// Run: node scripts/smoke-chat-grade.mjs <baseUrl>
// Uses only global fetch (Node 24) — no dependencies.
const base = process.argv[2] || 'http://127.0.0.1:18113';

let passed = 0;
let failed = 0;

function check(label, condition, detail = '') {
  if (condition) {
    passed += 1;
    console.log(`  PASS  ${label}`);
  } else {
    failed += 1;
    console.log(`  FAIL  ${label}${detail ? ` — ${detail}` : ''}`);
  }
}

async function api(method, path, { token, body } = {}) {
  const headers = {};
  if (body !== undefined) headers['content-type'] = 'application/json';
  if (token) headers.authorization = `Bearer ${token}`;
  const response = await fetch(`${base}${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = text;
  }
  return { status: response.status, body: json, text };
}

function ok(label, result) {
  check(`${label} (${result.status})`, result.status >= 200 && result.status < 300, result.text?.slice(0, 220));
  return result.body;
}

const uniq = () => Math.random().toString(36).slice(2, 9);

async function login(prefix) {
  const res = await api('POST', '/api/v1/auth/dev-login', {
    body: { email: `${prefix}.${uniq()}@dnk.test`, deviceId: `smoke-${uniq()}`, platform: 'web' },
  });
  return ok(`dev-login ${prefix}`, res);
}

const main = async () => {
  console.log(`Smoke: ${base}\n`);

  // ---- 1. sticker catalog -------------------------------------------------
  const catalog = ok('GET /stickers', await api('GET', '/api/v1/stickers'));
  check('catalog has 3 packs', catalog.packs?.length === 3, `got ${catalog.packs?.length}`);
  check('catalog has 18 stickers', catalog.total === 18, `got ${catalog.total}`);
  const firstSticker = catalog.packs?.[0]?.items?.[0]?.id;
  check('first sticker id resolved', typeof firstSticker === 'string' && firstSticker.length > 0);

  // ---- 2. two actors + conversation --------------------------------------
  const a = await login('smoke.a');
  const b = await login('smoke.b');
  const created = ok(
    'POST /conversations',
    await api('POST', '/api/v1/conversations', { token: a.accessToken, body: { userId: b.user.id } }),
  );
  const cid = created.conversation.id;
  check('conversation id present', typeof cid === 'string');

  // ---- 3. sticker message -------------------------------------------------
  const sticker = ok(
    'POST sticker message',
    await api('POST', `/api/v1/conversations/${cid}/messages`, {
      token: a.accessToken,
      body: { type: 'sticker', stickerId: firstSticker },
    }),
  );
  check('sticker type stored', sticker.message.type === 'sticker', sticker.message.type);
  check('stickerId stored', sticker.message.stickerId === firstSticker, String(sticker.message.stickerId));
  check('sticker has no media', sticker.message.mediaUrl === null, String(sticker.message.mediaUrl));
  check('sticker emoji fallback text', (sticker.message.text ?? '').length > 0, sticker.message.text);

  const badSticker = await api('POST', `/api/v1/conversations/${cid}/messages`, {
    token: a.accessToken,
    body: { type: 'sticker', stickerId: 'khong_ton_tai' },
  });
  check('unknown sticker rejected 400', badSticker.status === 400, String(badSticker.status));

  // ---- 4. reply to a sticker ---------------------------------------------
  const textMsg = ok(
    'POST text message',
    await api('POST', `/api/v1/conversations/${cid}/messages`, {
      token: a.accessToken,
      body: { type: 'text', text: 'mùa thu Hà Nội' },
    }),
  );
  const reply = ok(
    'POST reply to sticker',
    await api('POST', `/api/v1/conversations/${cid}/messages`, {
      token: b.accessToken,
      body: { type: 'text', text: 'Nhãn dán đẹp', replyToId: sticker.message.id },
    }),
  );
  check('reply preview type=sticker', reply.message.replyTo?.type === 'sticker', reply.message.replyTo?.type);
  check('reply preview carries stickerId', reply.message.replyTo?.stickerId === firstSticker);

  // ---- 5. generic reaction by message id ---------------------------------
  const reacted = ok(
    'POST /messages/:id/reaction',
    await api('POST', `/api/v1/messages/${textMsg.message.id}/reaction`, {
      token: b.accessToken,
      body: { emoji: '❤️' },
    }),
  );
  check('reaction resolved the conversation', reacted.conversationId === cid);
  check('reaction count is 1', reacted.message.reactions?.[0]?.count === 1);
  check('reaction mine flag', reacted.message.reactions?.[0]?.mine === true);

  const unreacted = ok(
    'DELETE /messages/:id/reaction',
    await api('DELETE', `/api/v1/messages/${textMsg.message.id}/reaction?emoji=${encodeURIComponent('❤️')}`, {
      token: b.accessToken,
    }),
  );
  check('unreact clears reactions', (unreacted.message.reactions ?? []).length === 0);

  // ---- 6. scoped search ---------------------------------------------------
  const scoped = ok(
    'GET /conversations/:id/search',
    await api('GET', `/api/v1/conversations/${cid}/search?q=${encodeURIComponent('mùa thu')}`, { token: b.accessToken }),
  );
  check('scoped search total', scoped.total === 1, `got ${scoped.total}`);
  check('scoped search item text', (scoped.items?.[0]?.text ?? '').includes('mùa thu'));

  const wildcard = ok(
    'GET scoped search %% (escaped)',
    await api('GET', `/api/v1/conversations/${cid}/search?q=${encodeURIComponent('%%')}`, { token: b.accessToken }),
  );
  check('wildcard is escaped', wildcard.total === 0, `got ${wildcard.total}`);

  // ---- 7. global search ---------------------------------------------------
  const global = ok(
    'GET /messages/search',
    await api('GET', `/api/v1/messages/search?q=${encodeURIComponent('mùa thu')}`, { token: a.accessToken }),
  );
  check('global search finds the message', global.items?.length === 1, `got ${global.items?.length}`);
  check('global hit carries the conversation', global.items?.[0]?.conversation?.id === cid);

  // ---- 8. batch forward ---------------------------------------------------
  const convA = ok(
    'POST second conversation',
    await api('POST', '/api/v1/conversations', { token: a.accessToken, body: { userId: b.user.id } }),
  );
  check('second conversation reuses the direct thread', convA.created === false, String(convA.created));

  const forward = ok(
    'POST batch forward',
    await api('POST', `/api/v1/conversations/${cid}/messages/forward`, {
      token: a.accessToken,
      body: {
        messageIds: [textMsg.message.id, sticker.message.id],
        targetConversationIds: [cid],
      },
    }),
  );
  check('forward ok', forward.ok === true);
  check('forward created 2 copies', forward.totalCreated === 2, `got ${forward.totalCreated}`);
  check('forward results per target', Array.isArray(forward.results) && forward.results.length === 1);

  const capped = await api('POST', `/api/v1/conversations/${cid}/messages/forward`, {
    token: a.accessToken,
    body: {
      messageIds: Array.from({ length: 21 }, () => textMsg.message.id),
      targetConversationIds: [cid],
    },
  });
  check('forward caps at 20 messages', capped.status === 400, String(capped.status));

  // ---- 9. membership guard ------------------------------------------------
  const outsider = await login('smoke.c');
  const forbiddenSearch = await api('GET', `/api/v1/conversations/${cid}/search?q=${encodeURIComponent('mùa')}`, {
    token: outsider.accessToken,
  });
  check('outsider cannot search the thread', forbiddenSearch.status === 403, String(forbiddenSearch.status));

  const outsiderReaction = await api('POST', `/api/v1/messages/${textMsg.message.id}/reaction`, {
    token: outsider.accessToken,
    body: { emoji: '❤️' },
  });
  check('outsider cannot react', outsiderReaction.status === 403, String(outsiderReaction.status));

  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
};

main().catch((error) => {
  console.error('SMOKE CRASHED:', error);
  process.exit(1);
});
