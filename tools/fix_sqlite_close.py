"""Fix `SqliteDb.close()` leaking the write mutex forever.

## The bug

```dart
async close(): Promise<void> {
  if (this.closed) return;
  this.closed = true;
  await this.acquire();          // ← takes the lock
  for (const reader of this.readers) reader.close();
  ...
  // never calls release()
}
```

`acquire()` pushes a promise onto the queue chain and returns a `release` callback.
`close()` awaits the acquire (so it runs after any in-flight statement) but **never
calls `release`**. The queue's tail therefore stays pending forever, which means:

  * every subsequent `all()` / `one()` / `run()` awaits a promise that never settles —
    it hangs instead of failing;
  * in a test suite that creates and closes many runtimes, the next runtime's first
    query can hang, which presents as "the suite froze" with no error.

This is a genuine correctness bug, not a shutdown nicety: after `close()` the object
must *fail*, not *hang*. A hang is unrecoverable and gives no diagnostic.

## The fix

Three parts, because the lock alone is not enough:

  1. `release()` in a `finally` so the lock cannot be lost even if a reader throws;
  2. a `closed` check at the top of every public method that throws a clear
     `Error('database is closed')` — a caller should learn immediately, not wait;
  3. `acquire()` itself rejects when closed, so a statement that was already queued
     before `close()` fails fast rather than waiting on a dead queue.

Run: python tools/fix_sqlite_close.py
"""
from __future__ import annotations

import io
import re
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\backend\src\db\sqlite.ts"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()
    applied = []

    # ---- 1) close(): release the lock it took --------------------------
    old_close = """  async close(): Promise<void> {
    if (this.closed) return;
    this.closed = true;
    await this.acquire();
    for (const reader of this.readers) reader.close();
    this.readers.length = 0;
    try {
      this.statements.clear();
      this.raw.close();
    } catch {
      // already closed
    }
  }"""

    new_close = """  async close(): Promise<void> {
    if (this.closed) return;
    // Take the write lock so no statement is mid-flight, then release it in
    // `finally`. The previous version forgot the release, which left the queue tail
    // permanently pending: every later query awaited a promise that never settled,
    // so callers HUNG instead of getting an error.
    const release = await this.acquire();
    try {
      this.closed = true;
      for (const reader of this.readers) {
        try {
          reader.close();
        } catch {
          // a reader may already be closed; closing the rest still matters
        }
      }
      this.readers.length = 0;
      try {
        this.statements.clear();
        this.raw.close();
      } catch {
        // already closed
      }
    } finally {
      release();
    }
  }"""

    if old_close in s:
        s = s.replace(old_close, new_close, 1)
        applied.append("close(): release the lock in finally")
    else:
        print("WARN: close() body did not match; inspect manually")

    # ---- 2) acquire(): reject early when closed ------------------------
    old_acquire = """  private acquire(): Promise<() => void> {
    const previous = this.queue;"""

    new_acquire = """  /** The error every call gets after `close()`. */
  private static readonly closedError = new Error('database is closed');

  private acquire(): Promise<() => void> {
    // Fail fast instead of queueing behind a dead queue. `close()` sets `closed`
    // while holding the lock, so anything arriving after it must not wait.
    if (this.closed) return Promise.reject(SqliteDb.closedError);
    const previous = this.queue;"""

    if old_acquire in s:
        s = s.replace(old_acquire, new_acquire, 1)
        applied.append("acquire(): reject when closed")
    else:
        print("WARN: acquire() did not match")

    # ---- 3) public methods: clear error when closed --------------------
    # Each of all/one/run/exec starts with `return this.withLock(...)` or similar.
    # Add a closed guard at the top of each.
    for method, signature in (
        ("all", "  async all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]> {"),
        ("one", "  async one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null> {"),
        ("run", "  async run(sql: string, params?: SqlParams): Promise<RunResult> {"),
        ("exec", "  async exec(sql: string): Promise<void> {"),
    ):
        if signature in s:
            guarded = signature + "\n    if (this.closed) throw SqliteDb.closedError;"
            s = s.replace(signature, guarded, 1)
            applied.append(f"{method}(): closed guard")

    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("applied:")
    for a in applied:
        print("  -", a)


if __name__ == "__main__":
    main()
