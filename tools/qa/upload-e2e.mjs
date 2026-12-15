import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';

const BASE = (process.env.BASE || 'http://localhost:8080').replace(/\/+$/, '');
const TEST_PASS = 'QaUpload!870Strong';
const JPEG_PATH = process.env.TEST_JPEG || '';

function buildValidLargeJpeg(targetBytes = 4_945_634) {
  // Minimal 1x1 SOF0 JPEG header + EOI wrapped around valid 0xFF 0xFE comment blocks
  // so sniffMime(), imageSize(), and polyglot scanners treat it as a real JPEG.
  const soi = Buffer.from([0xff, 0xd8]);
  const sof0 = Buffer.from([
    0xff, 0xc0, 0x00, 0x0b, 0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01, 0x11, 0x00,
  ]);
  const eoi = Buffer.from([0xff, 0xd9]);
  const chunks = [soi, sof0];
  let total = soi.length + sof0.length + eoi.length;
  const maxPayload = 65_000;
  while (total < targetBytes) {
    const remaining = targetBytes - total;
    const payloadLen = Math.min(maxPayload, Math.max(0, remaining - 4));
    const segLen = payloadLen + 2;
    const hdr = Buffer.from([0xff, 0xfe, (segLen >> 8) & 0xff, segLen & 0xff]);
    const body = Buffer.alloc(payloadLen, 0x20);
    chunks.push(hdr, body);
    total += 4 + payloadLen;
  }
  chunks.push(eoi);
  return Buffer.concat(chunks);
}

const runId = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`;
const results = [];

function pass(name, detail = '') {
  results.push({ name, ok: true, detail });
  console.log(`[PASS] ${name}${detail ? ` — ${detail}` : ''}`);
}

function fail(name, err) {
  const msg = err instanceof Error ? err.message : String(err);
  results.push({ name, ok: false, detail: msg });
  console.error(`[FAIL] ${name} — ${msg}`);
}

async function api(method, path, { token, body } = {}) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = `Bearer ${token}`;
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(30_000),
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = { raw: text };
  }
  return { status: res.status, data };
}

function expect2xx(res, label) {
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`${label} HTTP ${res.status}: ${JSON.stringify(res.data)}`);
  }
  return res.data;
}

async function main() {
  console.log(`Running DNK Upload & UGC Flow E2E against ${BASE} (runId=${runId})`);
  const jpegBytes =
    JPEG_PATH && existsSync(JPEG_PATH) ? readFileSync(JPEG_PATH) : buildValidLargeJpeg(4_945_634);
  assert.ok(jpegBytes.length > 3_000_000 && jpegBytes.length < 6_000_000, `Unexpected fixture size: ${jpegBytes.length}`);
  const jpegB64 = jpegBytes.toString('base64');

  let token = '';
  try {
    const email = `qa_upload_${runId}@example.com`;
    const reg = expect2xx(
      await api('POST', '/api/v1/auth/register', {
        body: {
          email,
          password: TEST_PASS,
          displayName: 'QA Upload User',
          deviceId: `qa-upload-dev-${runId}`,
          platform: 'web',
        },
      }),
      'register',
    );
    token = reg.accessToken;
    pass('1. Register user', `id=${reg.user.id}`);

    const uploadedUrls = {};
    for (const purpose of ['post', 'avatar', 'room']) {
      const up = expect2xx(
        await api('POST', '/api/v1/media', {
          token,
          body: {
            dataBase64: jpegB64,
            mimeType: 'image/jpeg',
            purpose,
          },
        }),
        `upload ${purpose}`,
      );
      assert.ok(up.url, `missing url for ${purpose}`);
      const fetchPath = up.url.startsWith('http') ? up.url : `${BASE}${up.url}`;
      const imgRes = await fetch(fetchPath, { signal: AbortSignal.timeout(15_000) });
      assert.equal(imgRes.status, 200, `GET ${fetchPath} returned ${imgRes.status}`);
      assert.match(imgRes.headers.get('content-type') || '', /^image\/jpeg/i, `unexpected content-type for ${purpose}`);
      const fetchedBytes = Buffer.from(await imgRes.arrayBuffer());
      assert.equal(fetchedBytes.length, jpegBytes.length, `downloaded size mismatch for ${purpose}`);
      uploadedUrls[purpose] = up.url;
    }
    pass('2. Upload & fetch 4.94 MB JPEG (post/avatar/room)', Object.values(uploadedUrls).join(', '));

    const postRes = expect2xx(
      await api('POST', '/api/v1/posts', {
        token,
        body: {
          content: `QA Upload Post ${runId}`,
          imageUrls: [uploadedUrls.post],
          visibility: 'public',
        },
      }),
      'create post',
    );
    const postId = postRes.post?.id ?? postRes.id;
    assert.ok(postId, 'missing post id');
    pass('3. Create community post with uploaded image', `postId=${postId}`);

    const profileRes = expect2xx(
      await api('PATCH', '/api/v1/users/me', {
        token,
        body: { avatarUrl: uploadedUrls.avatar },
      }),
      'update avatar',
    );
    assert.equal((profileRes.user ?? profileRes).avatarUrl, uploadedUrls.avatar);
    pass('4. Update user avatarUrl', uploadedUrls.avatar);

    const roomRes = expect2xx(
      await api('POST', '/api/v1/rooms', {
        token,
        body: {
          title: `QA Cover Room ${runId}`,
          topic: 'Tâm sự',
          coverUrl: uploadedUrls.room,
          guestSeatCount: 8,
        },
      }),
      'create room with cover',
    );
    const roomObj = roomRes.room ?? roomRes;
    assert.equal(roomObj.coverUrl, uploadedUrls.room);
    await api('POST', `/api/v1/rooms/${roomObj.id}/end`, {
      token,
      body: { reason: 'qa_upload_done' },
    }).catch(() => {});
    pass('5. Create live room with coverUrl', `roomId=${roomObj.id}`);

    // 6. Negative check: >6 MB JPEG for purpose='post' returns clean 400 (never 500/413)
    const oversizedBuf = Buffer.concat([jpegBytes, Buffer.alloc(2 * 1024 * 1024, 0x00)]);
    const overRes = await api('POST', '/api/v1/media', {
      token,
      body: {
        dataBase64: oversizedBuf.toString('base64'),
        mimeType: 'image/jpeg',
        purpose: 'post',
      },
    });
    assert.equal(overRes.status, 400, `expected 400 for >6MB post image, got ${overRes.status}: ${JSON.stringify(overRes.data)}`);
    pass('6. Reject >6 MB post upload cleanly with 400', `${oversizedBuf.length} bytes -> HTTP 400`);
  } catch (err) {
    fail('Upload E2E', err);
  } finally {
    if (token) {
      const del = await api('DELETE', '/api/v1/me/delete', {
        token,
        body: { password: TEST_PASS, confirmPhrase: 'XÓA TÀI KHOẢN' },
      });
      if (del.status >= 200 && del.status < 300) {
        pass('7. Cleanup QA account', 'soft-deleted');
      } else {
        fail('7. Cleanup QA account', `HTTP ${del.status}`);
      }
    }
  }

  const failed = results.filter((r) => !r.ok);
  console.log(`\nSUMMARY: ${results.length - failed.length}/${results.length} checks passed`);
  process.exit(failed.length === 0 ? 0 : 1);
}

main();
