/**
 * Probe the exact shapes the failing tests depend on, so the assertions can be
 * written from measurement instead of guesswork.
 *
 * Prints: new-user starting balance, admin grant result, gift send result, the
 * gift:event payload, and the leaderboard row shape.
 */
import { startTestServer, uniqueEmail } from '../test/helpers.ts';

const server = await startTestServer();

try {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const victim = await server.devLogin(uniqueEmail('probe.victim'));

  // 1) starting balance of a brand-new account
  const w0 = await server.api('GET', '/api/v1/wallet', { token: victim.accessToken });
  console.log('1) new user wallet:', JSON.stringify(w0.json));

  // 2) admin grant
  const grant = await server.api('POST', `/api/v1/admin/users/${victim.user.id}/diamonds`, {
    token: admin.accessToken,
    body: { amount: 100, note: 'probe' },
  });
  console.log('2) grant status:', grant.status, 'body:', JSON.stringify(grant.json));
  const w1 = await server.api('GET', '/api/v1/wallet', { token: victim.accessToken });
  console.log('   wallet after grant:', JSON.stringify(w1.json));

  // 3) create a room + send a gift
  const dj = await server.devLogin(uniqueEmail('probe.dj'));
  const room = await server.api('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Probe Room', topic: 'probe' },
  });
  const roomId = room.json?.id ?? room.json?.room?.id;
  console.log('3) room status:', room.status, 'id:', roomId);
  await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: dj.accessToken, body: {} });

  const gift = await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
    token: victim.accessToken,
    body: { giftCode: 'aurora', count: 1, receiverId: dj.user.id },
  });
  console.log('4) gift status:', gift.status, 'body:', JSON.stringify(gift.json).slice(0, 500));

  // 5) gift totals on the room
  const hist = await server.api('GET', `/api/v1/rooms/${roomId}`);
  console.log('5) room status field:', JSON.stringify(hist.json?.giftDiamondTotal));

  // 6) leaderboard shapes
  const lb = await server.api('GET', '/api/v1/gifts/leaderboard');
  console.log('6) gift leaderboard:', lb.status, JSON.stringify(lb.json).slice(0, 300));
  const vipLb = await server.api('GET', '/api/v1/vip/leaderboard?period=all');
  console.log('   vip leaderboard:', vipLb.status, JSON.stringify(vipLb.json).slice(0, 300));

  // 7) catalogue effect field for the first gift
  const cat = await server.api('GET', '/api/v1/gifts/catalog');
  const first = (cat.json?.items ?? [])[0];
  console.log('7) first gift:', JSON.stringify({
    code: first?.code,
    effect: first?.effect,
    renderer: first?.renderer,
    diamonds: first?.diamonds,
  }));
} finally {
  await server.close();
}
