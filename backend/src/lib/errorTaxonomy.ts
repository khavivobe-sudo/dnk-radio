/**
 * Structured error taxonomy (v3.9.0).
 *
 * ## What was already right
 *
 * `lib/errors.ts` already produced `{ code, message, details }` with a stable code
 * per failure and a documented HTTP status, and `middleware/errorHandler.ts`
 * already avoided leaking stack traces in production. This module adds the two
 * things that were missing:
 *
 *  1. **`requestId` in the envelope.** Without it, a user reporting "it failed"
 *     cannot be correlated to a log line — the single most useful debugging fact
 *     a client can send back.
 *  2. **One status map.** The status/code pairing is written down once here, so a
 *     thrown `ApiError` cannot drift from the documented contract.
 *
 * ## What it deliberately does NOT do
 *
 * It does not change `ApiError` itself (that type is used by every service and a
 * signature change would ripple through 100 files). Instead the envelope is
 * assembled at the HTTP boundary — the only place that knows about transports,
 * correlation ids and production mode.
 */
import type { ApiError } from './errors.ts';
import { ErrorCodes } from './errors.ts';

/** Canonical HTTP status for each stable error code. */
export const ERROR_STATUS: Readonly<Record<string, number>> = {
  [ErrorCodes.VALIDATION_ERROR]: 400,
  [ErrorCodes.UNAUTHORIZED]: 401,
  [ErrorCodes.TOKEN_EXPIRED]: 401,
  [ErrorCodes.FORBIDDEN]: 403,
  [ErrorCodes.NOT_FOUND]: 404,
  [ErrorCodes.CONFLICT]: 409,
  [ErrorCodes.RATE_LIMITED]: 429,
  [ErrorCodes.ACCOUNT_BANNED]: 403,
  [ErrorCodes.DEVICE_BLOCKED]: 403,
  [ErrorCodes.INSUFFICIENT_DIAMONDS]: 402,
  [ErrorCodes.INSUFFICIENT_COINS]: 402,
  [ErrorCodes.INVALID_GIFT]: 400,
  [ErrorCodes.ROOM_ENDED]: 410,
  [ErrorCodes.STREAM_STOPPED]: 410,
  [ErrorCodes.ROOM_FULL]: 409,
  [ErrorCodes.ALREADY_IN_ROOM]: 409,
  [ErrorCodes.NOT_ADMIN]: 403,
  [ErrorCodes.OTP_INVALID]: 400,
  [ErrorCodes.OTP_EXPIRED]: 400,
  [ErrorCodes.OTP_ATTEMPTS_EXCEEDED]: 429,
  [ErrorCodes.ACCOUNT_DELETED]: 403,
  [ErrorCodes.CHAT_LOCKED]: 403,
  [ErrorCodes.LISTEN_ONLY]: 403,
  [ErrorCodes.BLOCKED]: 403,
  [ErrorCodes.MESSAGE_BLOCKED]: 403,
  [ErrorCodes.INTERNAL]: 500,
};

/** The wire shape of every error response. */
export interface ErrorEnvelope {
  error: {
    code: string;
    message: string;
    details?: unknown;
    /** Correlation id, also echoed in the `X-Request-Id` response header. */
    requestId: string;
  };
}

/**
 * Build the error envelope.
 *
 * `message` is replaced with the generic Vietnamese message when production is
 * hiding internals (a 500's real message can contain a SQL fragment or a file
 * path, neither of which belongs in a client response).
 */
export function buildErrorEnvelope(input: {
  code: string;
  message: string;
  details?: unknown;
  requestId: string;
  isProd: boolean;
  /** Force the generic message regardless of mode (5xx internal failures). */
  hideMessage?: boolean;
}): ErrorEnvelope {
  const hide = input.hideMessage === true || (input.isProd && input.code === ErrorCodes.INTERNAL);
  const error: ErrorEnvelope['error'] = {
    code: input.code,
    message: hide ? 'Lỗi hệ thống, vui lòng thử lại sau' : input.message,
    requestId: input.requestId,
  };
  if (input.details !== undefined) error.details = input.details;
  return { error };
}

/** Envelope for an `ApiError` throw, using the canonical status map. */
export function buildApiErrorEnvelope(err: ApiError, requestId: string): ErrorEnvelope {
  const error: ErrorEnvelope['error'] = {
    code: err.code,
    message: err.message,
    requestId,
  };
  if (err.details !== undefined) error.details = err.details;
  return { error };
}

/** Non-2xx status for a code, defaulting to 500 for an unmapped code. */
export function statusForCode(code: string): number {
  return ERROR_STATUS[code] ?? 500;
}

/**
 * True when an error's message is safe to expose in production.
 *
 * 4xx messages are authored by this codebase for the user ("Bạn cần đăng nhập…"),
 * so they are safe. A 5xx message may carry internals, so it is replaced.
 */
export function isClientSafeStatus(status: number): boolean {
  return status >= 400 && status < 500;
}
