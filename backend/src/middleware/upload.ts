/**
 * Upload parsing middleware: `multipart/form-data` (buffer-based, dependency
 * free) and JSON `{ dataBase64 }` are both accepted by the media route.
 */
import express, { type Request } from 'express';
import type { Config } from '../config.ts';
import { badRequest } from '../lib/errors.ts';

export interface MultipartPart {
  name: string;
  filename: string | null;
  mimeType: string | null;
  buffer: Buffer;
}

export function rawMultipartBody(config: Config) {
  const limit = `${Math.max(2, config.maxUploadMb + 2)}mb`;
  return express.raw({ type: ['multipart/form-data'], limit });
}

export function parseMultipart(body: Buffer, contentType: string): MultipartPart[] {
  const match = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(contentType ?? '');
  const boundary = match?.[1] ?? match?.[2]?.trim();
  if (!boundary) throw badRequest('Thiếu boundary trong multipart/form-data');
  const delimiter = Buffer.from(`--${boundary}`);
  const headerSeparator = Buffer.from('\r\n\r\n');
  const parts: MultipartPart[] = [];

  let position = body.indexOf(delimiter);
  if (position < 0) throw badRequest('Dữ liệu multipart không hợp lệ');
  while (position >= 0) {
    let cursor = position + delimiter.length;
    if (body[cursor] === 0x2d && body[cursor + 1] === 0x2d) break; // closing --
    if (body[cursor] === 0x0d && body[cursor + 1] === 0x0a) cursor += 2;
    const headerEnd = body.indexOf(headerSeparator, cursor);
    if (headerEnd < 0) break;
    const headerText = body.toString('utf8', cursor, headerEnd);
    const nextDelimiter = body.indexOf(delimiter, headerEnd + headerSeparator.length);
    if (nextDelimiter < 0) break;
    let dataEnd = nextDelimiter;
    if (dataEnd - 2 >= 0 && body[dataEnd - 2] === 0x0d && body[dataEnd - 1] === 0x0a) dataEnd -= 2;

    let name = '';
    let filename: string | null = null;
    let mimeType: string | null = null;
    for (const line of headerText.split('\r\n')) {
      const [rawKey, ...rest] = line.split(':');
      const key = (rawKey ?? '').trim().toLowerCase();
      const value = rest.join(':').trim();
      if (key === 'content-disposition') {
        const nameMatch = /name="([^"]*)"/i.exec(value);
        if (nameMatch) name = nameMatch[1];
        const filenameMatch = /filename="([^"]*)"/i.exec(value);
        if (filenameMatch) filename = filenameMatch[1];
      } else if (key === 'content-type') {
        mimeType = value;
      }
    }
    if (name) {
      parts.push({ name, filename, mimeType, buffer: body.subarray(headerEnd + headerSeparator.length, dataEnd) });
    }
    position = nextDelimiter;
  }
  return parts;
}

export function readMultipartFile(req: Request): MultipartPart | null {
  const body = req.body as unknown;
  if (!Buffer.isBuffer(body)) {
    const contentType = req.headers['content-type'] ?? '';
    if (!contentType.startsWith('multipart/form-data')) return null;
    throw badRequest('Dữ liệu multipart trống');
  }
  const contentType = req.headers['content-type'] ?? '';
  const parts = parseMultipart(body, contentType);
  const filePart = parts.find((part) => part.name === 'file' && part.filename !== null) ?? parts.find((p) => p.name === 'file');
  return filePart ?? null;
}
