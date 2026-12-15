/** SEC-SINGLE-SESSION: only one active session per account at a time by default. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer();
});

after(async () => {
  await server.close();
});

function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = new Promise<any>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('timeout waiting for session:ready')), 5000);
    socket.once('session:ready', (d) => {
      clearTimeout(t);
      resolve(d);
    });
  });
  const connected = new Promise<void>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    socket.once('connect', () => {
      clearTimeout(t);
      resolve();
    });
    socket.once('connect_error', (err) => {
      clearTimeout(t);
      reject(err);
    });
  });
  return connected.then(() => ({ socket, ready }));
}

test('second device login replaces old session with 401 SESSION_REPLACED and disconnects old socket', async () => {
  const email = uniqueEmail('single');
  const password = 'SingleSession#2026';

  const reg = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/register', {
      body: { email, password, displayName: 'Single User', deviceId: 'dev-A', platform: 'android' },
    }),
    'register device A',
  );
  const sA = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: email, password, deviceId: 'dev-A', platform: 'android' },
    }),
    'login device A',
  );

  // Connect live socket for device A and wait until authenticated.
  const connA = await connectSocket(sA.accessToken);
  await connA.ready;

  const revokedPromise = new Promise<any>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('timeout waiting for session:revoked')), 5000);
    connA.socket.once('session:revoked', (payload) => {
      clearTimeout(t);
      resolve(payload);
    });
  });

  // Device B logs in with the same account.
  const sB = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: email, password, deviceId: 'dev-B', platform: 'web' },
    }),
    'login device B',
  );
  assert.notEqual(sB.accessToken, sA.accessToken);
  assert.equal(sB.user.id, reg.user.id);

  // Device A socket must receive session:revoked with reason 'session_replaced'.
  const revoked = await revokedPromise;
  assert.equal(revoked?.reason, 'session_replaced');
  connA.socket.disconnect();

  // Device A old accessToken -> 401 SESSION_REPLACED.
  const meOld = await server.api('GET', '/api/v1/auth/me', { token: sA.accessToken });
  expectError(meOld, 401, 'SESSION_REPLACED', 'old accessToken after replacement');

  // Device A old refreshToken -> 401 SESSION_REPLACED.
  const refOld = await server.api('POST', '/api/v1/auth/refresh', {
    body: { refreshToken: sA.refreshToken },
  });
  expectError(refOld, 401, 'SESSION_REPLACED', 'old refreshToken after replacement');

  // Device B new accessToken -> 200 OK.
  const meNew = await server.api('GET', '/api/v1/auth/me', { token: sB.accessToken });
  assert.equal(meNew.status, 200);
});
