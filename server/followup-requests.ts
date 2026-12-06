import { createHash } from 'node:crypto';
import { mkdirSync, readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { writeStateJson } from './state-json.ts';
import type { FollowupIssue } from './turns.ts';

const digest = (value: string) => createHash('sha256').update(value).digest('hex');
const issuePriority = ['outcome_unknown', 'interaction_required', 'background_interaction_required', 'execution_failed'] satisfies FollowupIssue[];

function issueKey(project: string, thread: string, rollout: string) {
  const normalized = path.resolve(rollout);
  return digest(JSON.stringify([project, thread, process.platform === 'win32' ? normalized.toLowerCase() : normalized]));
}

export type FollowupReceipt = { textDigest: string } & (
  { status: 'pending'; rolloutPath?: string } |
  { status: 'queued'; rolloutPath: string; queuedSubmissionId: string } |
  { status: 'accepted'; turnId: string } |
  { status: 'rejected'; httpStatus: number; error: string }
);

export function followupRequestKey(device: string, project: string, session: string, requestId: string) {
  return digest(JSON.stringify([device, project, session, requestId]));
}

export function followupClientMessageId(key: string) {
  // The phone derives the same UUID while the receipt is in flight or lost.
  // Keep this encoding stable for persisted drafts and existing history.
  const variant = ((Number.parseInt(key[16], 16) & 3) | 8).toString(16);
  return `${key.slice(0, 8)}-${key.slice(8, 12)}-8${key.slice(13, 16)}-${variant}${key.slice(17, 20)}-${key.slice(20, 32)}`;
}

export class FollowupRequests {
  readonly #directory: string;
  readonly #issueDirectory: string;
  readonly #issueFiles: Set<string>;
  readonly #issueCache = new Map<string, ReadonlyMap<string, FollowupIssue>>();

  constructor(state: string) {
    this.#directory = path.join(state, 'followup-requests');
    this.#issueDirectory = path.join(state, 'followup-issues');
    try {
      this.#issueFiles = new Set(readdirSync(this.#issueDirectory).filter((name) => /^[0-9a-f]{64}\.json$/.test(name)));
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') console.error('无法读取手机追问结果。');
      this.#issueFiles = new Set();
    }
  }

  #file(key: string) { return path.join(this.#directory, `${key}.json`); }

  read(key: string): FollowupReceipt | undefined {
    try {
      const record = JSON.parse(readFileSync(this.#file(key), 'utf8'));
      if (!record || typeof record.textDigest !== 'string' || !/^[0-9a-f]{64}$/.test(record.textDigest)) throw new Error();
      if (record.status === 'pending' && (record.rolloutPath === undefined ||
          (typeof record.rolloutPath === 'string' && path.isAbsolute(record.rolloutPath)))) return record;
      if (record.status === 'queued' && typeof record.rolloutPath === 'string' && path.isAbsolute(record.rolloutPath) &&
          typeof record.queuedSubmissionId === 'string' && record.queuedSubmissionId) return record;
      if (record.status === 'accepted' && typeof record.turnId === 'string' && record.turnId) return record;
      if (record.status === 'rejected' && typeof record.error === 'string' &&
          Number.isInteger(record.httpStatus) && record.httpStatus >= 400 && record.httpStatus < 600) return record;
      throw new Error('Invalid follow-up receipt');
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
      throw error;
    }
  }

  claim(key: string, textDigest: string, rolloutPath: string): boolean {
    mkdirSync(this.#directory, { recursive: true, mode: 0o700 });
    return writeStateJson(this.#file(key), { status: 'pending', textDigest, rolloutPath }, true);
  }

  finish(key: string, receipt: Exclude<FollowupReceipt, { status: 'pending' }>) {
    writeStateJson(this.#file(key), receipt);
  }

  #readIssues(file: string): ReadonlyMap<string, FollowupIssue> | undefined {
    const cached = this.#issueCache.get(file);
    if (cached || !this.#issueFiles.has(file)) return cached;
    const issues = new Map<string, FollowupIssue>();
    try {
      const rows: unknown = JSON.parse(readFileSync(path.join(this.#issueDirectory, file), 'utf8'));
      if (Array.isArray(rows)) {
        for (const row of rows) {
          if (Array.isArray(row) && typeof row[0] === 'string' && /^[\w-]{1,128}$/.test(row[0]) &&
              issuePriority.includes(row[1])) issues.set(row[0], row[1]);
        }
      }
    } catch { console.error('无法读取手机追问结果。'); }
    this.#issueCache.set(file, issues);
    return issues;
  }

  issues(project: string, thread: string, rollout: string) {
    if (this.#issueFiles.size) return this.#readIssues(`${issueKey(project, thread, rollout)}.json`);
  }

  recordIssue(project: string, thread: string, rollout: string, turnId: string, issue: FollowupIssue) {
    const file = `${issueKey(project, thread, rollout)}.json`;
    const current = this.#readIssues(file);
    const previous = current?.get(turnId);
    if (previous && issuePriority.indexOf(previous) >= issuePriority.indexOf(issue)) return current;
    const next = new Map(current);
    next.set(turnId, issue);
    mkdirSync(this.#issueDirectory, { recursive: true, mode: 0o700 });
    writeStateJson(path.join(this.#issueDirectory, file), [...next]);
    this.#issueFiles.add(file);
    this.#issueCache.set(file, next);
    return next;
  }
}

export function followupTextDigest(text: string) { return digest(text); }
