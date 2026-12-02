/** 404 + centralized error envelope (contract §0). Never leaks stack traces in prod. */
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { ErrorCodes, isApiError } from '../lib/errors.ts';
import { buildApiErrorEnvelope, buildErrorEnvelope } from '../lib/errorTaxonomy.ts';
import { logger } from '../lib/logger.ts';
import { requestId } from '../lib/http.ts';

export function notFoundHandler(req: Request, res: Response): void {
  // The 404 keeps the same envelope as every other error, including the
  // correlation id, so a client reporting a broken link can be traced.
  res.status(404).json(
    buildErrorEnvelope({
      code: ErrorCodes.NOT_FOUND,
      message: 'Không tìm thấy tài nguyên',
      requestId: requestId(req),
      isProd: false,
    }),
  );
}

interface BodyParserError extends Error {
  type?: string;
  status?: number;
  statusCode?: number;
  body?: unknown;
}

/**
 * Central error translator.
 *
 * Every branch answers with the same envelope shape — `{ error: { code, message,
 * details?, requestId } }` — so a client can switch on `code` and a support
 * engineer can paste `requestId` into the log query. The `requestId` is added
 * here (v3.9.0) because this is the only layer that knows both the correlation id
 * and the transport.
 */
export function errorHandler(config: Config) {
  return (err: unknown, req: Request, res: Response, next: NextFunction): void => {
    if (res.headersSent) {
      next(err);
      return;
    }
    const rid = requestId(req);

    if (isApiError(err)) {
      if (err.status >= 500) {
        logger.error('api_error', { requestId: rid, code: err.code, error: err.message });
      }
      // A 409 that says "the same request is still in flight" must tell the
      // client how long to wait, or every retry is an immediate hammer on a
      // request that has not finished yet. The gift pipeline sets this on the
      // error object; a 429 from the service layer carries it in `details`.
      // Reading both keeps the header on the wire whichever path produced it.
      const onError = (err as Error & { retryAfterSec?: number }).retryAfterSec;
      const onDetails =
        err.details && typeof err.details === 'object'
          ? (err.details as { retryAfterSec?: number }).retryAfterSec
          : undefined;
      const retryAfterSec = typeof onError === 'number' ? onError : onDetails;
      if (typeof retryAfterSec === 'number' && retryAfterSec > 0) {
        res.setHeader('Retry-After', String(retryAfterSec));
      }
      res.status(err.status).json(buildApiErrorEnvelope(err, rid));
      return;
    }

    const parserError = err as BodyParserError;
    if (parserError?.type === 'entity.too.large' || parserError?.status === 413) {
      res.status(413).json(
        buildErrorEnvelope({
          code: ErrorCodes.VALIDATION_ERROR,
          message: 'Dữ liệu gửi lên quá lớn',
          requestId: rid,
          isProd: config.isProd,
        }),
      );
      return;
    }
    if (parserError?.type === 'entity.parse.failed') {
      res.status(400).json(
        buildErrorEnvelope({
          code: ErrorCodes.VALIDATION_ERROR,
          message: 'JSON không hợp lệ',
          requestId: rid,
          isProd: config.isProd,
        }),
      );
      return;
    }
    // SyntaxError from express.json in some versions
    if (err instanceof SyntaxError && 'body' in (err as object)) {
      res.status(400).json(
        buildErrorEnvelope({
          code: ErrorCodes.VALIDATION_ERROR,
          message: 'JSON không hợp lệ',
          requestId: rid,
          isProd: config.isProd,
        }),
      );
      return;
    }

    const message = err instanceof Error ? err.message : String(err);
    logger.error('unhandled_error', {
      requestId: rid,
      method: req.method,
      path: req.originalUrl,
      error: message,
      stack: config.isProd ? undefined : err instanceof Error ? err.stack : undefined,
    });
    // A 500's own message can contain a SQL fragment or an absolute path, so it is
    // never sent to the client — not even in development (the log has it).
    res.status(500).json(
      buildErrorEnvelope({
        code: ErrorCodes.INTERNAL,
        message: config.isProd ? 'Lỗi hệ thống, vui lòng thử lại sau' : `Internal error: ${message}`,
        requestId: rid,
        isProd: config.isProd,
        hideMessage: config.isProd,
      }),
    );
  };
}
