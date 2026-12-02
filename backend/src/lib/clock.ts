/** Clock helpers. All timestamps are epoch milliseconds (UTC) internally. */

export function nowMs(): number {
  return Date.now();
}

/** ISO-8601 UTC string ("2026-10-26T09:50:02.123Z") or null. */
export function iso(ms: number | null | undefined): string | null {
  if (ms === null || ms === undefined || Number.isNaN(ms)) return null;
  return new Date(ms).toISOString();
}

export function fromIso(value: string | null | undefined): number | null {
  if (!value) return null;
  const t = Date.parse(value);
  return Number.isNaN(t) ? null : t;
}

export const SECOND_MS = 1000;
export const MINUTE_MS = 60_000;
export const HOUR_MS = 3_600_000;
export const DAY_MS = 86_400_000;

export function uptimeSec(): number {
  return Math.round(process.uptime());
}

export function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => {
    const t = setTimeout(resolve, ms);
    if (typeof t.unref === 'function') t.unref();
  });
}

/** ISO string exactly at `ms`, or now when omitted. */
export function isoNow(): string {
  return new Date().toISOString();
}
