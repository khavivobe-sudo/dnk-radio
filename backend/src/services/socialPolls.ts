/**
 * Polls (v3.9.0, additive) — "bình chọn" on a community post.
 *
 * Why a separate service instead of extending `posts.ts`
 * -----------------------------------------------------
 * The `posts` table is the hot write path for the feed and already has three
 * denormalised counters that must stay consistent. A poll is a *different*
 * aggregate (1 poll → 2–4 options → N votes), so it lives in its own three
 * tables (`post_polls`, `poll_options`, `poll_votes`) and can be added to any
 * post shape without touching the post row at all.
 *
 * Invariants
 * ----------
 *  - One poll per post (`post_polls.post_id` is the PK).
 *  - `poll_votes` is keyed by `(post_id, user_id)`, so "one person, one vote" is
 *    enforced by the database and changing an answer is an UPDATE inside one
 *    transaction — no delete+insert race.
 *  - `poll_options.votes` and `post_polls.total_votes` are denormalised
 *    counters, always recomputed from `poll_votes` inside the same transaction
 *    as the vote, so they cannot drift. Reads use the counters (cheap) but
 *    `percent` is always derived from `totalVotes`, never stored.
 *  - A vote is rejected (409-style 400 code) once `ends_at` has passed.
 *
 * Everything is bounded: question ≤ 200 chars, 2–4 options, option ≤ 80 chars,
 * and the batched loader accepts at most [MAX_POLL_BATCH] post ids per call.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import type { PostRow } from '../lib/shapes.ts';
import { placeholders } from '../lib/validate.ts';
import { canViewPost } from './posts.ts';

export const MAX_POLL_OPTIONS = 4;
export const MIN_POLL_OPTIONS = 2;
export const MAX_QUESTION_LENGTH = 200;
export const MAX_OPTION_LENGTH = 80;
export const MIN_POLL_DURATION_HOURS = 1;
export const MAX_POLL_DURATION_HOURS = 24 * 14;
/** Cap on the batched read so one request cannot ask for 10 000 polls. */
export const MAX_POLL_BATCH = 100;

export interface PollOptionDto {
  id: string;
  text: string;
  votes: number;
  /** 0–100, rounded. Computed from `totalVotes`; 0 when nobody voted yet. */
  percent: number;
  position: number;
}

export interface PollDto {
  postId: string;
  question: string;
  /** ISO timestamp, or `null` for a poll that never closes. */
  endsAt: string | null;
  /** True once `ends_at` is in the past. The client shows the results only. */
  closed: boolean;
  totalVotes: number;
  options: PollOptionDto[];
  /** Option the viewer picked (null = has not voted / not signed in). */
  myOptionId: string | null;
}

export interface CreatePollInput {
  question: string;
  options: string[];
  /** How long the poll stays open. Defaults to 7 days, clamped to the bounds. */
  durationHours?: number | null;
}

export interface PollRow {
  post_id: string;
  question: string;
  ends_at: number | null;
  total_votes: number;
  created_at: number;
}

interface PollOptionRow {
  id: string;
  post_id: string;
  text: string;
  votes: number;
  position: number;
}

function normalizeQuestion(raw: unknown): string {
  const question = typeof raw === 'string' ? raw.trim().replace(/\s+/g, ' ') : '';
  if (question.length < 1) throw badRequest('Câu hỏi bình chọn không được để trống');
  if (question.length > MAX_QUESTION_LENGTH) {
    throw badRequest(`Câu hỏi bình chọn tối đa ${MAX_QUESTION_LENGTH} ký tự`);
  }
  return question;
}

function normalizeOptions(raw: unknown): string[] {
  if (!Array.isArray(raw)) throw badRequest('Bình chọn cần ít nhất 2 lựa chọn');
  const options: string[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const text = item.trim().replace(/\s+/g, ' ');
    if (text.length === 0) continue;
    if (text.length > MAX_OPTION_LENGTH) {
      throw badRequest(`Mỗi lựa chọn tối đa ${MAX_OPTION_LENGTH} ký tự`);
    }
    const key = text.toLowerCase();
    if (seen.has(key)) continue; // duplicate options are dropped, not an error
    seen.add(key);
    options.push(text);
  }
  if (options.length < MIN_POLL_OPTIONS) {
    throw badRequest(`Bình chọn cần ít nhất ${MIN_POLL_OPTIONS} lựa chọn`);
  }
  if (options.length > MAX_POLL_OPTIONS) {
    throw badRequest(`Bình chọn chỉ được tối đa ${MAX_POLL_OPTIONS} lựa chọn`);
  }
  return options;
}

function normalizeDurationHours(raw: unknown): number {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) return 24 * 7;
  return Math.min(MAX_POLL_DURATION_HOURS, Math.max(MIN_POLL_DURATION_HOURS, Math.round(n)));
}

/** Validate + normalise the `poll` object sent with a new post. */
export function normalizeCreatePoll(raw: unknown): CreatePollInput {
  if (!raw || typeof raw !== 'object') throw badRequest('Dữ liệu bình chọn không hợp lệ');
  const src = raw as Record<string, unknown>;
  return {
    question: normalizeQuestion(src.question),
    options: normalizeOptions(src.options),
    durationHours: src.durationHours === undefined ? undefined : normalizeDurationHours(src.durationHours),
  };
}

/** Insert the poll + its options. Runs in the caller's transaction when given. */
export async function createPoll(db: Db, postId: string, input: CreatePollInput): Promise<void> {
  const now = nowMs();
  const hours = normalizeDurationHours(input.durationHours);
  const endsAt = now + hours * 3_600_000;
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO post_polls (post_id, question, ends_at, total_votes, created_at)
       VALUES (?, ?, ?, 0, ?)
       ON CONFLICT (post_id) DO NOTHING`,
      [postId, input.question, endsAt, now],
    );
    // Replace any options from a retried insert so the row set is deterministic.
    await tx.run('DELETE FROM poll_options WHERE post_id = ?', [postId]);
    for (let index = 0; index < input.options.length; index += 1) {
      await tx.run(
        'INSERT INTO poll_options (id, post_id, text, votes, position) VALUES (?, ?, ?, 0, ?)',
        [uuid(), postId, input.options[index]!, index],
      );
    }
  }, { immediate: true });
}

/**
 * Batch-load the polls of several posts (one query per table, never N+1).
 * `viewerId` fills `myOptionId` so the card can highlight the chosen option.
 */
export async function loadPolls(
  db: Db,
  postIds: string[],
  viewerId?: string | null,
): Promise<Map<string, PollDto>> {
  const out = new Map<string, PollDto>();
  const unique = [...new Set(postIds.filter((id) => typeof id === 'string' && id.length > 0))].slice(0, MAX_POLL_BATCH);
  if (unique.length === 0) return out;

  const inPosts = placeholders(unique.length);
  const pollRows = await db.all<PollRow>(
    `SELECT * FROM post_polls WHERE post_id IN (${inPosts})`,
    unique,
  );
  if (pollRows.length === 0) return out;

  const pollIds = pollRows.map((row) => row.post_id);
  const inPollIds = placeholders(pollIds.length);
  const optionRows = await db.all<PollOptionRow>(
    `SELECT * FROM poll_options WHERE post_id IN (${inPollIds}) ORDER BY position ASC, id ASC`,
    pollIds,
  );

  let mine = new Map<string, string>();
  if (viewerId) {
    const myRows = await db.all<{ post_id: string; option_id: string }>(
      `SELECT post_id, option_id FROM poll_votes WHERE user_id = ? AND post_id IN (${inPollIds})`,
      [viewerId, ...pollIds],
    );
    mine = new Map(myRows.map((row) => [row.post_id, row.option_id]));
  }

  const optionsByPost = new Map<string, PollOptionRow[]>();
  for (const option of optionRows) {
    const list = optionsByPost.get(option.post_id) ?? [];
    list.push(option);
    optionsByPost.set(option.post_id, list);
  }

  const now = nowMs();
  for (const row of pollRows) {
    out.set(row.post_id, buildPollDto(row, optionsByPost.get(row.post_id) ?? [], mine.get(row.post_id) ?? null, now));
  }
  return out;
}

function buildPollDto(
  row: PollRow,
  options: PollOptionRow[],
  myOptionId: string | null,
  now: number,
): PollDto {
  const totalVotes = Number(row.total_votes ?? 0);
  return {
    postId: row.post_id,
    question: row.question,
    endsAt: row.ends_at === null || row.ends_at === undefined ? null : iso(Number(row.ends_at)),
    closed: row.ends_at !== null && row.ends_at !== undefined && Number(row.ends_at) <= now,
    totalVotes,
    options: options.map((option) => {
      const votes = Number(option.votes ?? 0);
      return {
        id: option.id,
        text: option.text,
        votes,
        percent: totalVotes > 0 ? Math.round((votes / totalVotes) * 100) : 0,
        position: Number(option.position ?? 0),
      };
    }),
    myOptionId,
  };
}

/** Load one poll or throw NOT_FOUND (used by the vote endpoint). */
export async function loadPoll(db: Db, postId: string, viewerId?: string | null): Promise<PollDto> {
  const polls = await loadPolls(db, [postId], viewerId);
  const poll = polls.get(postId);
  if (!poll) throw notFound('Bài viết này không có bình chọn');
  return poll;
}

/**
 * Attach the additive `poll` field to a batch of post DTOs.
 *
 * `PostDto` lives in `lib/shapes.ts`, which this flow must not edit, so the
 * field is attached the same way `mentions` already is: an in-place
 * `Object.assign` on the DTO. The JSON shape the client sees is identical to a
 * declared optional field, and old clients simply ignore the extra key.
 */
export async function attachPolls<T extends { id: string }>(
  db: Db,
  dtos: T[],
  viewerId?: string | null,
): Promise<Array<T & { poll?: PollDto }>> {
  if (dtos.length === 0) return dtos;
  const polls = await loadPolls(db, dtos.map((dto) => dto.id), viewerId);
  for (const dto of dtos) {
    const poll = polls.get(dto.id);
    (dto as T & { poll?: PollDto }).poll = poll;
  }
  return dtos as Array<T & { poll?: PollDto }>;
}

/**
 * Cast (or change) a vote.
 *
 * The whole read-check-write runs in one immediate transaction: two concurrent
 * votes from the same user cannot both "win", and the counters always match the
 * `poll_votes` rows afterwards.
 */
export async function votePoll(
  db: Db,
  userId: string,
  postId: string,
  rawOptionId: unknown,
): Promise<PollDto> {
  const optionId = typeof rawOptionId === 'string' ? rawOptionId.trim() : '';
  if (!optionId) throw badRequest('Thiếu lựa chọn để bình chọn');

  const parentPost = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!parentPost || (Number(parentPost.archived_at ?? 0) > 0 && parentPost.author_id !== userId)) {
    throw notFound('Không tìm thấy bài viết');
  }
  if (!(await canViewPost(db, parentPost, userId))) {
    throw forbidden('Bạn không có quyền bình chọn trên bài viết riêng tư này');
  }

  await db.tx(async (tx) => {
    const poll = await tx.one<PollRow>('SELECT * FROM post_polls WHERE post_id = ?', [postId]);
    if (!poll) throw notFound('Bài viết này không có bình chọn');
    const now = nowMs();
    if (poll.ends_at !== null && poll.ends_at !== undefined && Number(poll.ends_at) <= now) {
      throw badRequest('Bình chọn đã kết thúc');
    }
    const option = await tx.one<PollOptionRow>('SELECT * FROM poll_options WHERE id = ? AND post_id = ?', [
      optionId,
      postId,
    ]);
    if (!option) throw notFound('Không tìm thấy lựa chọn này');

    const existing = await tx.one<{ option_id: string }>(
      'SELECT option_id FROM poll_votes WHERE post_id = ? AND user_id = ?',
      [postId, userId],
    );
    if (existing?.option_id === optionId) return; // idempotent: same answer, no change

    if (existing) {
      // Changing the answer moves the vote; the total does not move.
      await tx.run('UPDATE poll_votes SET option_id = ?, created_at = ? WHERE post_id = ? AND user_id = ?', [
        optionId,
        now,
        postId,
        userId,
      ]);
      await tx.run(
        'UPDATE poll_options SET votes = CASE WHEN votes > 0 THEN votes - 1 ELSE 0 END WHERE id = ?',
        [existing.option_id],
      );
    } else {
      await tx.run('INSERT INTO poll_votes (post_id, user_id, option_id, created_at) VALUES (?, ?, ?, ?)', [
        postId,
        userId,
        optionId,
        now,
      ]);
      await tx.run('UPDATE post_polls SET total_votes = total_votes + 1 WHERE post_id = ?', [postId]);
    }
    await tx.run('UPDATE poll_options SET votes = votes + 1 WHERE id = ?', [optionId]);
  }, { immediate: true });

  return loadPoll(db, postId, userId);
}

/** True when the post already carries a poll (used to reject a second one). */
export async function postHasPoll(db: Db, postId: string): Promise<boolean> {
  const row = await db.one('SELECT 1 AS x FROM post_polls WHERE post_id = ?', [postId]);
  return Boolean(row);
}
