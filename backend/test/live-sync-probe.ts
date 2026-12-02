/**
 * A dependency-free model of the client-side liveness rules, for the backend
 * suite to assert against.
 *
 * Why this exists: the monotonic-timestamp rule that keeps a delayed socket frame
 * from resurrecting an ended room lives in the **Flutter** client
 * (`apps/mobile/lib/core/state/live_presence_state.dart`). The Flutter side has
 * its own widget tests, but the rule is a protocol invariant, and a regression in
 * it is exactly the kind of bug that only shows up on a flaky network — so it is
 * also pinned here, against the same server payloads, in the same process that
 * produces them.
 *
 * Keep this in sync with the Dart implementation. It is deliberately small: if
 * the two ever disagree, the Dart one is the one that ships and this one is the
 * spec that must be corrected.
 */
export interface LiveStateFrame {
  roomId: string;
  djId: string;
  isLive: boolean;
  serverTimeMs: number;
}

export class LivePresenceTestProbe {
  private readonly appliedAt = new Map<string, number>();
  private readonly live = new Map<string, boolean>();

  /** Returns true when the frame was applied. */
  apply(frame: LiveStateFrame): boolean {
    const previous = this.appliedAt.get(frame.roomId);
    if (previous !== undefined && frame.serverTimeMs < previous) return false;
    this.appliedAt.set(frame.roomId, frame.serverTimeMs);
    this.live.set(frame.roomId, frame.isLive);
    return true;
  }

  isLive(roomId: string): boolean {
    return this.live.get(roomId) ?? false;
  }

  known(roomId: string): boolean {
    return this.live.has(roomId);
  }
}
