/**
 * API error type + stable error codes (contract §0).
 *
 * Every non-2xx response is rendered by middleware/errorHandler.ts as:
 *   { "error": { "code", "message", "details?" } }
 */

export const ErrorCodes = {
  VALIDATION_ERROR: 'VALIDATION_ERROR',
  UNAUTHORIZED: 'UNAUTHORIZED',
  TOKEN_EXPIRED: 'TOKEN_EXPIRED',
  SESSION_REPLACED: 'SESSION_REPLACED',
  FORBIDDEN: 'FORBIDDEN',
  NOT_FOUND: 'NOT_FOUND',
  CONFLICT: 'CONFLICT',
  RATE_LIMITED: 'RATE_LIMITED',
  ACCOUNT_BANNED: 'ACCOUNT_BANNED',
  DEVICE_BLOCKED: 'DEVICE_BLOCKED',
  INSUFFICIENT_DIAMONDS: 'INSUFFICIENT_DIAMONDS',
  INSUFFICIENT_COINS: 'INSUFFICIENT_COINS',
  INVALID_GIFT: 'INVALID_GIFT',
  ROOM_ENDED: 'ROOM_ENDED',
  STREAM_STOPPED: 'STREAM_STOPPED',
  ROOM_FULL: 'ROOM_FULL',
  ALREADY_IN_ROOM: 'ALREADY_IN_ROOM',
  NOT_ADMIN: 'NOT_ADMIN',
  OTP_INVALID: 'OTP_INVALID',
  OTP_EXPIRED: 'OTP_EXPIRED',
  OTP_ATTEMPTS_EXCEEDED: 'OTP_ATTEMPTS_EXCEEDED',
  ACCOUNT_DELETED: 'ACCOUNT_DELETED',
  CHAT_LOCKED: 'CHAT_LOCKED',
  LISTEN_ONLY: 'LISTEN_ONLY',
  BLOCKED: 'BLOCKED',
  MESSAGE_BLOCKED: 'MESSAGE_BLOCKED',
  INTERNAL: 'INTERNAL',
} as const;

export type ErrorCode = (typeof ErrorCodes)[keyof typeof ErrorCodes];

/** Human-friendly (Vietnamese where the client displays it) default messages. */
const DEFAULT_MESSAGES: Record<string, string> = {
  VALIDATION_ERROR: 'Dữ liệu không hợp lệ',
  UNAUTHORIZED: 'Bạn cần đăng nhập để tiếp tục',
  TOKEN_EXPIRED: 'Phiên đăng nhập đã hết hạn',
  SESSION_REPLACED: 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.',
  FORBIDDEN: 'Bạn không có quyền thực hiện thao tác này',
  NOT_FOUND: 'Không tìm thấy tài nguyên',
  CONFLICT: 'Dữ liệu đã tồn tại',
  RATE_LIMITED: 'Quá nhiều yêu cầu, vui lòng thử lại sau',
  ACCOUNT_BANNED: 'Tài khoản của bạn đã bị khóa',
  DEVICE_BLOCKED: 'Thiết bị này đã bị chặn',
  INSUFFICIENT_DIAMONDS: 'Không đủ kim cương',
  INSUFFICIENT_COINS: 'Bạn không đủ xu để tặng quà này, hãy nạp thêm xu nhé',
  INVALID_GIFT: 'Món quà này không tồn tại hoặc đã ngừng bán',
  ROOM_ENDED: 'Phòng đã kết thúc',
  STREAM_STOPPED: 'Luồng phát đã bị dừng bởi ban quản trị',
  ROOM_FULL: 'Phòng đã đầy người nghe',
  ALREADY_IN_ROOM: 'Bạn đã ở trong phòng này',
  NOT_ADMIN: 'Chỉ quản trị viên mới có thể thực hiện thao tác này',
  OTP_INVALID: 'Mã xác thực không đúng',
  OTP_EXPIRED: 'Mã xác thực đã hết hạn',
  OTP_ATTEMPTS_EXCEEDED: 'Bạn đã nhập sai quá nhiều lần, vui lòng yêu cầu mã mới',
  ACCOUNT_DELETED: 'Tài khoản này đã bị xoá',
  CHAT_LOCKED: 'DJ đã tạm khoá trò chuyện trong phòng',
  LISTEN_ONLY: 'Phòng đang ở chế độ chỉ nghe, không thể lên mic',
  BLOCKED: 'Bạn không thể nhắn tin với người dùng này',
  MESSAGE_BLOCKED: 'Người dùng này đã giới hạn ai được nhắn tin cho họ',
  INTERNAL: 'Lỗi hệ thống, vui lòng thử lại sau',
};

export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly details: unknown;

  constructor(status: number, code: string, message?: string, details?: unknown) {
    super(message ?? DEFAULT_MESSAGES[code] ?? code);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.details = details;
  }

  toJSON(): { error: { code: string; message: string; details?: unknown } } {
    const error: { code: string; message: string; details?: unknown } = {
      code: this.code,
      message: this.message,
    };
    if (this.details !== undefined) error.details = this.details;
    return { error };
  }
}

export function isApiError(err: unknown): err is ApiError {
  return err instanceof ApiError;
}

export const badRequest = (message?: string, details?: unknown): ApiError =>
  new ApiError(400, ErrorCodes.VALIDATION_ERROR, message, details);
/** 400 with a specific error code (e.g. EDIT_WINDOW_EXPIRED, CANNOT_LEAVE_GROUP). */
export const badRequestCode = (message: string, code: string): ApiError => new ApiError(400, code, message);
export const unauthorized = (message?: string): ApiError =>
  new ApiError(401, ErrorCodes.UNAUTHORIZED, message);
export const tokenExpired = (): ApiError => new ApiError(401, ErrorCodes.TOKEN_EXPIRED);
export const forbidden = (message?: string, code: string = ErrorCodes.FORBIDDEN): ApiError =>
  new ApiError(403, code, message);
export const notFound = (message?: string, code: string = ErrorCodes.NOT_FOUND): ApiError =>
  new ApiError(404, code, message);
export const conflict = (message?: string, code: string = ErrorCodes.CONFLICT): ApiError =>
  new ApiError(409, code, message);
export const rateLimited = (retryAfterSec?: number): ApiError =>
  new ApiError(429, ErrorCodes.RATE_LIMITED, undefined, retryAfterSec ? { retryAfterSec } : undefined);
export const insufficientDiamonds = (required: number, balance: number): ApiError =>
  new ApiError(402, ErrorCodes.INSUFFICIENT_DIAMONDS, 'Không đủ kim cương', { required, balance });
export const roomEnded = (): ApiError => new ApiError(410, ErrorCodes.ROOM_ENDED, 'Phòng đã kết thúc');
export const streamStopped = (message?: string): ApiError =>
  new ApiError(410, ErrorCodes.STREAM_STOPPED, message);
export const roomFull = (): ApiError => new ApiError(409, ErrorCodes.ROOM_FULL, 'Phòng đã đầy người nghe');
export const alreadyInRoom = (): ApiError => new ApiError(409, ErrorCodes.ALREADY_IN_ROOM);
export const notAdmin = (): ApiError => new ApiError(403, ErrorCodes.NOT_ADMIN);
export const internal = (message?: string): ApiError => new ApiError(500, ErrorCodes.INTERNAL, message);
