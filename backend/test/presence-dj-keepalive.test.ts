import assert from 'node:assert/strict';
import test from 'node:test';

import { PresenceStore } from '../src/realtime/presence.ts';

test('last visible listener leaving does not finalize or evict a hidden DJ', () => {
  const store = new PresenceStore();
  try {
    let finalized = false;
    store.onRoomFinalized(() => {
      finalized = true;
    });

    // DJ joins hidden with an active socket.
    store.add('room-1', 'dj-1', { hidden: true, socketId: 'sock-dj' });
    assert.equal(store.isPresent('room-1', 'dj-1'), true);
    assert.equal(store.count('room-1'), 0);

    // One listener joins, then leaves.
    store.add('room-1', 'listener-1', { socketId: 'sock-l1' });
    assert.equal(store.count('room-1'), 1);

    const delta = store.remove('room-1', 'listener-1');
    assert.equal(delta.removed, true);
    assert.equal(delta.count, 0);

    // The DJ must remain present and no finalize timer should be armed.
    assert.equal(store.isPresent('room-1', 'dj-1'), true);
    assert.equal((store as unknown as { finalizeTimers: Map<string, unknown> }).finalizeTimers.size, 0);
    assert.equal(finalized, false);

    // Once the DJ leaves too, finalize timer IS armed.
    store.remove('room-1', 'dj-1', 'sock-dj');
    assert.equal(store.isPresent('room-1', 'dj-1'), false);
    assert.equal((store as unknown as { finalizeTimers: Map<string, unknown> }).finalizeTimers.size, 1);
  } finally {
    store.dispose();
  }
});
