/** E2EE keyring backup + recipientPublicKey storage tests. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let userA: Session;
let userB: Session;

before(async () => {
  server = await startTestServer();
  userA = await server.devLogin(uniqueEmail('e2ee-a'));
  userB = await server.devLogin(uniqueEmail('e2ee-b'));
});

after(async () => {
  await server.close();
});

test('E2EE backup GET/PUT stores per-user envelope and prevents cross-user access', async () => {
  const initialA = expectOk<{ backup: string | null }>(
    await server.api('GET', '/api/v1/e2ee/backup', { token: userA.accessToken }),
    'initial empty backup',
  );
  assert.equal(initialA.backup, null);

  const envelope = JSON.stringify({ v: 1, kdf: 'pbkdf2-sha256', it: 60000, ct: 'abc123' });
  const putRes = expectOk<{ ok: boolean; updatedAt: string }>(
    await server.api('PUT', '/api/v1/e2ee/backup', {
      token: userA.accessToken,
      body: { backup: envelope },
    }),
    'put backup',
  );
  assert.equal(putRes.ok, true);

  const getA = expectOk<{ backup: string | null }>(
    await server.api('GET', '/api/v1/e2ee/backup', { token: userA.accessToken }),
    'read own backup',
  );
  assert.equal(getA.backup, envelope);

  // User B only ever sees B's own backup (null), never A's.
  const getB = expectOk<{ backup: string | null }>(
    await server.api('GET', '/api/v1/e2ee/backup', { token: userB.accessToken }),
    'user B isolated backup',
  );
  assert.equal(getB.backup, null);
});

test('recipientPublicKey persists across send, list, edit, and is cleared on unsend', async () => {
  const convRes = expectOk<{ conversation: { id: string } }>(
    await server.api('POST', '/api/v1/conversations', {
      token: userA.accessToken,
      body: { userId: userB.user.id },
    }),
    'open conversation',
  );
  const convId = convRes.conversation.id;

  const senderPub = randomBytes(32).toString('base64');
  const recipientPub = randomBytes(32).toString('base64');
  const nonce = randomBytes(12).toString('base64');
  const cipher = randomBytes(36).toString('base64');

  const sent = expectOk<{ message: { id: string; senderPublicKey: string; recipientPublicKey: string } }>(
    await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
      token: userA.accessToken,
      body: {
        type: 'text',
        isEncrypted: true,
        ciphertext: cipher,
        nonce,
        senderPublicKey: senderPub,
        recipientPublicKey: recipientPub,
        keyVersion: 1,
      },
    }),
    'send e2ee dm with recipientPublicKey',
  );
  assert.equal(sent.message.senderPublicKey, senderPub);
  assert.equal(sent.message.recipientPublicKey, recipientPub);

  const list = expectOk<{ items: Array<{ id: string; recipientPublicKey: string | null }> }>(
    await server.api('GET', `/api/v1/conversations/${convId}/messages`, { token: userA.accessToken }),
    'list messages',
  );
  const found = list.items.find((m) => m.id === sent.message.id);
  assert.equal(found?.recipientPublicKey, recipientPub);

  const recipientPub2 = randomBytes(32).toString('base64');
  const edited = expectOk<{ message: { recipientPublicKey: string | null } }>(
    await server.api('PATCH', `/api/v1/conversations/${convId}/messages/${sent.message.id}`, {
      token: userA.accessToken,
      body: {
        text: '',
        isEncrypted: true,
        ciphertext: randomBytes(36).toString('base64'),
        nonce: randomBytes(12).toString('base64'),
        senderPublicKey: senderPub,
        recipientPublicKey: recipientPub2,
      },
    }),
    'edit e2ee dm with recipientPublicKey',
  );
  assert.equal(edited.message.recipientPublicKey, recipientPub2);

  const unsent = expectOk<{ message: { recipientPublicKey: string | null } }>(
    await server.api('DELETE', `/api/v1/conversations/${convId}/messages/${sent.message.id}`, {
      token: userA.accessToken,
    }),
    'unsend clears keys',
  );
  assert.equal(unsent.message.recipientPublicKey, null);
});
