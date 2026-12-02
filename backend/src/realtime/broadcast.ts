/** Fan-out helpers. Every emit is a no-op when the realtime server is not up (REST-only tests). */
import type { Server } from 'socket.io';
import { getIo } from './io.ts';

export function roomChannel(roomId: string): string {
  return `room:${roomId}`;
}

export function userChannel(userId: string): string {
  return `user:${userId}`;
}

export const ADMINS_CHANNEL = 'admins';

export function emitRoom(roomId: string, event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(roomChannel(roomId)).emit(event, payload);
}

export function emitRoomExcept(roomId: string, exceptSocketIds: string[], event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  let target = io.to(roomChannel(roomId));
  for (const socketId of exceptSocketIds) target = target.except(socketId);
  target.emit(event, payload);
}

export function emitUser(userId: string, event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(userChannel(userId)).emit(event, payload);
}

export function emitAdmins(event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(ADMINS_CHANNEL).emit(event, payload);
}

export function emitSocket(socket: { emit: (event: string, payload: unknown) => boolean }, event: string, payload: unknown): void {
  socket.emit(event, payload);
}

/** Throttled leaderboard update (max 1 emission/sec/room-less global channel). */
let lastLeaderboardEmit = 0;
let pendingLeaderboard: (() => unknown) | null = null;
let leaderboardTimer: NodeJS.Timeout | null = null;

export function scheduleLeaderboardUpdate(build: () => unknown): void {
  pendingLeaderboard = build;
  const now = Date.now();
  if (leaderboardTimer) return;
  const wait = Math.max(0, 1000 - (now - lastLeaderboardEmit));
  const timer = setTimeout(() => {
    leaderboardTimer = null;
    lastLeaderboardEmit = Date.now();
    const builder = pendingLeaderboard;
    pendingLeaderboard = null;
    if (!builder) return;
    try {
      emitBroadcast('leaderboard:update', builder());
    } catch {
      // best effort
    }
  }, wait);
  timer.unref?.();
  leaderboardTimer = timer;
}

/** Broadcast to every connected socket (`io.emit`). */
export function emitBroadcast(event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.emit(event, payload);
}

export type { Server };
