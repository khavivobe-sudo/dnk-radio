/**
 * Per-speaker audio level relay.
 *
 * ## Why the server has to be involved
 *
 * The client can read `audioLevel` from its own WebRTC stats, but only for the peers
 * it happens to have a healthy `inbound-rtp` report for. On several platforms (and
 * always over the SFU bridge where the media does not terminate locally) that report
 * is missing, so a purely client-side meter shows every speaker at the same level.
 *
 * The publisher already knows its own microphone level exactly. Relaying that number
 * to the room is cheap — one small broadcast per speaker per 100 ms — and it makes
 * the meter correct on every platform.
 *
 * ## Why this is not a privacy leak
 *
 * A level is a single float in 0..1 with no audio content, no text and no identity
 * beyond the user id the room already sees. It is the same information as a
 * "speaking" indicator, only finer. It is never persisted: nothing is written to the
 * database and nothing outlives the socket.
 *
 * ## Rate limiting
 *
 * A misbehaving client could otherwise flood the room with level frames. The relay
 * enforces a per-socket token bucket (12/s, burst 6) and clamps the value, so a
 * hostile publisher cannot turn this into an amplifier.
 */
import type { Socket } from 'socket.io';
import { emitRoomExcept } from './broadcast.ts';
import { presence } from './presence.ts';

/** Shape sent to the room. */
export interface AudioLevelPayload {
  roomId: string;
  userId: string;
  /** Smoothed microphone level, 0..1. */
  level: number;
  /** True when the publisher considers itself speaking. */
  speaking: boolean;
}

/** Token bucket per socket: 12 frames/s sustained, burst 6. */
const BUCKET_CAPACITY = 6;
const BUCKET_REFILL_PER_SEC = 12;

interface LevelBucket {
  tokens: number;
  at: number;
}

/**
 * Reads and updates the caller's level bucket.
 *
 * Returns false when the socket has exceeded its allowance and the frame should be
 * dropped silently — a rate-limit error on a level frame would spam the client's
 * error handler for something the user did not do.
 */
function allowLevelFrame(socket: Socket): boolean {
  const now = Date.now();
  const bucket: LevelBucket = (socket.data.levelBucket ??= { tokens: BUCKET_CAPACITY, at: now });
  const elapsed = now - bucket.at;
  bucket.at = now;
  bucket.tokens = Math.min(BUCKET_CAPACITY, bucket.tokens + (elapsed / 1000) * BUCKET_REFILL_PER_SEC);
  if (bucket.tokens < 1) return false;
  bucket.tokens -= 1;
  return true;
}

/**
 * Registers the `audio:level` handler on one socket.
 *
 * The publisher sends `{ roomId, level, speaking? }` about ten times a second while
 * it is unmuted. The handler validates, clamps and relays it to everyone else in the
 * room. The sender is excluded because it already knows its own level — echoing it
 * back would double the traffic for no information.
 */
export function registerAudioLevelHandler(socket: Socket, userId: string): void {
  socket.on('audio:level', (payload: unknown) => {
    const data = payload as { roomId?: unknown; level?: unknown; speaking?: unknown } | null;
    const roomId = typeof data?.roomId === 'string' ? data.roomId : null;
    if (!roomId) return;

    // Only members actually in the room may publish a level; otherwise any
    // authenticated socket could paint a meter in any room.
    if (!presence.isPresent(roomId, userId)) return;
    presence.touch(roomId, userId);

    if (!allowLevelFrame(socket)) return;

    const raw = typeof data?.level === 'number' ? data.level : Number(data?.level);
    if (!Number.isFinite(raw)) return;
    // Clamp rather than reject: a client with a slightly out-of-range meter should
    // still light up, it should just not be able to send 900.
    const level = Math.max(0, Math.min(1, raw));
    const speaking = Boolean(data?.speaking) || level > 0.06;

    // A muted publisher has nothing to say; skip the frame entirely so a forgotten
    // meter cannot keep a seat lit.
    if (socket.data.micOn === false) return;

    emitRoomExcept(roomId, [socket.id], 'audio:level', {
      roomId,
      userId,
      level,
      speaking,
    } satisfies AudioLevelPayload);
  });
}
