import { randomUUID } from 'node:crypto';
import { realpath } from 'node:fs/promises';
import path from 'node:path';
import { digest, renderImageBuffer } from './images.ts';
import { assignModel, resolvedModel, sessionModel } from './models.ts';
import type { ReportedModel } from './models.ts';
import { within } from './projects.ts';
import type { Project } from './projects.ts';
import { sessionTitle, turnActivity, turnDirectory, turnUpdate } from './turns.ts';
import type { Content, SessionTitle, Status, Turn } from './turns.ts';

export const openCodeTool = { id: 'opencode', name: 'OpenCode' };
export class OpenCodeUnavailable extends Error {}

type SourceSession = {
  id: string; title?: string; parentID?: string; model?: { id?: string };
  outcome?: string; time?: { created?: number; updated?: number }; location?: { directory?: string };
};
type SourceMessage = {
  id: string; type: string; text?: string; model?: { id?: string }; time?: { created?: number; completed?: number };
  finish?: string; outcome?: string; content?: { type?: string; text?: string }[];
  files?: { data?: string; mime?: string }[];
};
type SessionEntry = { session: SourceSession; project: Project; directory: string };
type Snapshot = { epoch: string; revision: number; entries: { id: string; fingerprint: string; revision: number }[] };
type SummaryModel = { updatedAt: number | undefined; projectId: string; model: ReportedModel };
type Summary = ReportedModel & SessionTitle & { id: string; source: string; tool: typeof openCodeTool; project: string;
  projectId: string; updatedAt: string; status: Status };
type RequestOptions = { before?: string; around?: string; after?: string };

const idPattern = /^[\w-]{1,128}$/;
const outcomes = new Map<string, Status>([['succeeded', 'completed'], ['failed', 'failed'], ['interrupted', 'interrupted']]);
const imageMime = /^image\/(?:png|jpe?g|gif|webp)$/i;
const maxImageData = Math.ceil(24 * 1024 * 1024 * 4 / 3) + 4;
const maxResponseBytes = 48 * 1024 * 1024;
const maxHistoryBytes = 128 * 1024 * 1024;

function iso(value: unknown): string {
  return typeof value === 'number' && Number.isFinite(value) && Math.abs(value) < 8.64e15 ? new Date(value).toISOString() : '';
}

export function openCodeOrigin(endpoint: string): string {
  const url = new URL(endpoint);
  if (url.protocol !== 'http:' || !['127.0.0.1', '[::1]'].includes(url.hostname) || url.username || url.password ||
      url.pathname !== '/' || url.search || url.hash) {
    throw new Error('OpenCode 地址应为本机回环 HTTP 地址，例如 http://127.0.0.1:4096。');
  }
  return url.origin;
}

class OpenCodeApi {
  readonly origin: string;
  readonly headers: Record<string, string> = { Accept: 'application/json' };

  constructor(endpoint: string, username: string, password?: string) {
    this.origin = openCodeOrigin(endpoint);
    if (password) this.headers.Authorization = `Basic ${Buffer.from(`${username}:${password}`).toString('base64')}`;
  }

  async get<T>(route: string, query?: URLSearchParams, allowMissing = false): Promise<{ value: T; bytes: number } | undefined> {
    try {
      const url = new URL(route, this.origin);
      if (query) url.search = query.toString();
      const response = await fetch(url, { method: 'GET', headers: this.headers, redirect: 'error', signal: AbortSignal.timeout(3500) });
      if (!response.ok || !response.headers.get('content-type')?.includes('application/json') || !response.body) {
        await response.body?.cancel();
        if (allowMissing && response.status === 404) return undefined;
        throw new Error('OpenCode response unavailable');
      }
      const reader = response.body.getReader();
      const chunks: Buffer[] = [];
      let bytes = 0;
      try {
        while (true) {
          const { value, done } = await reader.read();
          if (done) break;
          bytes += value.byteLength;
          if (bytes > maxResponseBytes) {
            await reader.cancel();
            throw new Error('OpenCode response exceeds limit');
          }
          chunks.push(Buffer.from(value));
        }
      } finally { reader.releaseLock(); }
      return { value: JSON.parse(Buffer.concat(chunks, bytes).toString('utf8')) as T, bytes };
    } catch { throw new OpenCodeUnavailable(); }
  }

  async pages<T>(route: string, initial: Record<string, string>, limit?: number, project?: (row: T) => T): Promise<T[] | undefined> {
    const entries: T[] = [];
    const seen = new Set<string>();
    let query = new URLSearchParams(initial);
    let bytes = 0;
    for (let page = 0; page < 200; page++) {
      const response = await this.get<{ data?: T[]; cursor?: { next?: string | null } }>(route, query, true);
      if (!response && !page) return undefined;
      const data = response?.value?.data;
      const next = response?.value?.cursor?.next;
      if (!response || !Array.isArray(data) || !response.value.cursor || (next != null && typeof next !== 'string')) break;
      bytes += response.bytes;
      if (bytes > maxHistoryBytes) break;
      entries.push(...(project ? data.map(project) : data));
      if (limit !== undefined && entries.length >= limit) return entries.slice(0, limit);
      if (!data.length || !next) return entries;
      if (seen.has(next)) break;
      seen.add(next);
      query = new URLSearchParams({ limit: initial.limit, cursor: next });
      if (initial.type) query.set('type', initial.type);
    }
    throw new OpenCodeUnavailable();
  }
}

export async function openCodePreviewRows(endpoint: string, detectOnly = false) {
  const api = new OpenCodeApi(endpoint, process.env.CLOVERTAP_OPENCODE_USERNAME || 'opencode', process.env.CLOVERTAP_OPENCODE_PASSWORD);
  const rows = await api.pages<SourceSession>('/api/session',
    { order: 'desc', limit: detectOnly ? '1' : '100', parentID: 'null' }, detectOnly ? 1 : undefined);
  if (!rows) throw new OpenCodeUnavailable();
  return rows.flatMap((item) => item?.location?.directory && typeof item.id === 'string' && idPattern.test(item.id) && !item.parentID
    ? [{ root: item.location.directory, id: item.id, title: item.title,
      updatedAt: iso(item.time?.updated) || iso(item.time?.created), ...sessionModel(item.model?.id) }] : []);
}

function activityMessage(row: SourceMessage): SourceMessage {
  return { id: row?.id, type: row?.type, time: row?.time, outcome: row?.outcome };
}

function publicTurns(rows: SourceMessage[], entry: SessionEntry, active: boolean, includeMessages: boolean) {
  const turns: Turn[] = [];
  const images = new Map<string, string>();
  const seen = new Set<string>();
  let turn: Turn | undefined;
  for (const row of rows) {
    if (!row || typeof row.id !== 'string' || !idPattern.test(row.id) || seen.has(row.id)) continue;
    if (row.type !== 'user' && row.type !== 'assistant' && row.type !== 'idle') continue;
    seen.add(row.id);
    const at = iso(row.time?.completed) || iso(row.time?.created);
    if (row.type === 'idle') {
      // The durable per-execution outcome belongs to the preceding turn.
      // Session-level outcomes and assistant step finishes can outlive that turn.
      const outcome = outcomes.get(row.outcome ?? '');
      if (turn && outcome && turn.status !== outcome) {
        turn.status = outcome;
        if (at > turn.updatedAt) turn.updatedAt = at;
      }
      continue;
    }
    if (row.type === 'user' || !turn) {
      turn = { id: row.id, order: turns.length, status: 'unknown', updatedAt: at, messages: [] };
      turns.push(turn);
    }
    if (at > turn.updatedAt) turn.updatedAt = at;
    if (row.type === 'assistant' && turn.status === 'unknown') turn.status = 'lastRunning';
    if (!includeMessages) continue;
    if (row.type === 'user') {
      assignModel(turn, sessionModel(row.model?.id));
      const text = typeof row.text === 'string' ? row.text : '';
      const content: Content[] = text ? [{ type: 'text', text }] : [];
      if (Array.isArray(row.files)) row.files.forEach((file, index) => {
        if (typeof file?.mime !== 'string' || !/^image\//i.test(file.mime)) return;
        const data = typeof file.data === 'string' && file.data.length > 0 && file.data.length <= maxImageData && imageMime.test(file.mime)
          ? file.data : undefined;
        const id = digest(JSON.stringify([entry.project.id, entry.session.id, row.id, index, data && digest(data)])).slice(0, 40);
        if (data) images.set(id, data);
        content.push({ type: 'image', id, available: Boolean(data) });
      });
      if (content.length) turn.messages.push({ id: row.id, role: 'user', phase: 'request', text, content });
      continue;
    }
    const model = row.outcome === 'failed' ? {} : resolvedModel(row.model?.id);
    assignModel(turn, sessionModel(turn.modelSource === 'selected' ? turn.modelId : undefined, model.actualModelId));
    const progress = row.finish === 'tool-calls' || (!row.finish && !row.time?.completed);
    const text = Array.isArray(row.content) ? row.content.flatMap((part) =>
      part?.type === 'text' && typeof part.text === 'string' ? [part.text] : []).join('\n\n') : '';
    if (text.trim()) turn.messages.push({ id: row.id, role: 'assistant', phase: progress ? 'progress' : 'final', text, ...model });
  }
  if (active && turn && (turn.status === 'unknown' || turn.status === 'lastRunning')) turn.status = 'running';
  return { turns, images };
}

export class OpenCodeSessions {
  readonly #api: OpenCodeApi;
  readonly #projects: Project[];
  readonly #snapshots = new Map<string, Snapshot>();
  readonly #readers = new Map<string, ReturnType<OpenCodeSessions['readHistory']>>();
  #models = new Map<string, SummaryModel>();
  #active = new Set<string>();
  #summaries: Summary[] = [];
  #refresh?: Promise<void>;
  status: 'indexing' | 'ready' | 'unavailable' = 'indexing';

  constructor(endpoint: string, projects: Project[], username: string, password?: string) {
    this.#api = new OpenCodeApi(endpoint, username, password);
    this.#projects = projects;
  }

  async #entry(session: SourceSession | undefined): Promise<SessionEntry | undefined> {
    const directory = session?.location?.directory;
    if (!session || typeof session.id !== 'string' || !idPattern.test(session.id) || session.parentID ||
        typeof directory !== 'string' || !path.isAbsolute(directory)) return undefined;
    const project = this.#projects.find((item) => within(item.root, directory));
    if (!project) return undefined;
    const canonical = await realpath(directory).catch(() => undefined);
    if (!canonical || this.#projects.find((item) => within(item.root, canonical))?.id !== project.id) return undefined;
    return { project, session, directory: canonical };
  }

  async #owned(projectId: string, id: string) {
    const response = await this.#api.get<{ data?: SourceSession }>(`/api/session/${id}`, undefined, true);
    const entry = await this.#entry(response?.value?.data);
    return entry?.session.id === id && entry.project.id === projectId ? entry : undefined;
  }

  async #summaryModel(entry: SessionEntry) {
    const { session, project } = entry;
    const updatedAt = session.time?.updated;
    const cached = this.#models.get(session.id);
    if (cached && updatedAt !== undefined && cached.updatedAt === updatedAt && cached.projectId === project.id) return cached;
    const route = `/api/session/${session.id}/message`;
    const [assistants, users] = await Promise.all([
      this.#api.pages<SourceMessage>(route, { order: 'desc', limit: '1', type: 'assistant' }, 1),
      this.#api.pages<SourceMessage>(route, { order: 'desc', limit: '1', type: 'user' }, 1).catch(() => undefined),
    ]);
    const assistant = assistants?.[0];
    const user = users?.[0];
    const selected = (user?.type === 'user' ? user.model?.id : undefined) ?? session.model?.id;
    const actual = assistant?.type === 'assistant' && assistant.outcome !== 'failed' &&
      (!user || (assistant.time?.created ?? 0) >= (user.time?.created ?? 0))
      ? assistant.model?.id : undefined;
    if (!(await this.#owned(project.id, session.id))) return undefined;
    const model = sessionModel(selected, actual);
    return { updatedAt, projectId: project.id, model };
  }

  async #scan() {
    // Exact-directory filtering upstream would omit sessions in authorized descendants.
    // Read metadata from loopback, then authorize the canonical directory before reading messages.
    const [rows, active] = await Promise.all([
      this.#api.pages<SourceSession>('/api/session', { order: 'desc', limit: '100', parentID: 'null' }),
      this.#api.get<{ data?: Record<string, unknown> }>('/api/session/active'),
    ]);
    if (!rows || !active?.value?.data || typeof active.value.data !== 'object' || Array.isArray(active.value.data)) {
      throw new OpenCodeUnavailable();
    }
    const summaries: Summary[] = [];
    const models = new Map<string, SummaryModel>();
    const activeIds = new Set(Object.keys(active.value.data));
    const seen = new Set<string>();
    for (let start = 0; start < rows.length; start += 8) {
      const entries = await Promise.all(rows.slice(start, start + 8).map((row) => this.#entry(row)));
      await Promise.all(entries.map(async (entry) => {
        if (!entry || seen.has(entry.session.id)) return;
        const { session, project } = entry;
        seen.add(session.id);
        let model: ReportedModel;
        try {
          const recent = await this.#summaryModel(entry);
          if (!recent) return;
          models.set(session.id, recent);
          model = recent.model;
        } catch { model = sessionModel(session.model?.id); }
        summaries.push({ id: session.id, source: 'opencode-local', tool: openCodeTool, project: project.name,
          projectId: project.id, ...sessionTitle(typeof session.title === 'string' && session.title.trim() ? session.title : undefined),
          updatedAt: iso(session.time?.updated) || iso(session.time?.created),
          status: activeIds.has(session.id) ? 'running' : outcomes.get(session.outcome ?? '') ?? 'unknown', ...model });
      }));
    }
    this.#active = activeIds;
    this.#models = models;
    this.#summaries = summaries;
    this.status = 'ready';
  }

  refresh(): Promise<void> {
    return this.#refresh ??= this.#scan().catch(() => {
      this.#summaries = [];
      this.status = 'unavailable';
    }).finally(() => { this.#refresh = undefined; });
  }

  list() { return this.#summaries; }

  async previewTurns(projectId: string, id: string) {
    return (await this.readHistory(projectId, id, true))?.turns;
  }

  #version(key: string, turns: Turn[]) {
    const prior = this.#snapshots.get(key);
    const reset = !prior || prior.entries.some((entry, index) => entry.id !== turns[index]?.id);
    const epoch = reset ? randomUUID() : prior.epoch;
    let revision = reset ? 0 : prior.revision;
    const entries = turns.map((turn, index) => {
      const fingerprint = digest(JSON.stringify(turn));
      const previous = reset ? undefined : prior.entries[index];
      return previous?.fingerprint === fingerprint ? previous : { id: turn.id, fingerprint, revision: ++revision };
    });
    this.#snapshots.delete(key);
    this.#snapshots.set(key, { epoch, revision, entries });
    if (this.#snapshots.size > 64) this.#snapshots.delete(this.#snapshots.keys().next().value!);
    return { epoch, revision, turns: turns.map((turn, index) => ({ ...turn, revision: entries[index].revision })) };
  }

  private async readHistory(projectId: string, id: string, includeMessages: boolean) {
    const owner = await this.#owned(projectId, id);
    if (!owner) return undefined;
    const rows = await this.#api.pages<SourceMessage>(`/api/session/${id}/message`, { order: 'asc', limit: '30' }, undefined,
      includeMessages ? undefined : activityMessage);
    if (!rows) return undefined;
    const current = await this.#owned(projectId, id);
    if (!current || path.relative(owner.directory, current.directory) !== '') return undefined;
    return publicTurns(rows, current, this.#active.has(id), includeMessages);
  }

  #read(projectId: string, id: string, includeMessages = true) {
    if (!this.#projects.some((project) => project.id === projectId)) return undefined;
    if (this.status !== 'ready') throw new OpenCodeUnavailable();
    const key = `${projectId}/${id}/${includeMessages ? 'detail' : 'activity'}`;
    let reader = this.#readers.get(key);
    if (!reader) {
      if (this.#readers.size >= 8) throw new OpenCodeUnavailable();
      reader = this.readHistory(projectId, id, includeMessages).finally(() => this.#readers.delete(key));
      this.#readers.set(key, reader);
    }
    return reader;
  }

  async detail(projectId: string, id: string, { after, before, around }: RequestOptions) {
    const record = await this.#read(projectId, id);
    return record && turnUpdate(this.#version(`${projectId}/${id}`, record.turns), after, before, around);
  }

  async directory(projectId: string, id: string, before?: number) {
    const record = await this.#read(projectId, id);
    return record && turnDirectory(record.turns, before);
  }

  async activity(projectId: string, id: string) {
    const record = await this.#read(projectId, id, false);
    return record && turnActivity(record.turns);
  }

  async attachment(projectId: string, id: string, attachment: string, original: boolean) {
    const record = await this.#read(projectId, id);
    const data = record?.images.get(attachment);
    if (data) return renderImageBuffer(Buffer.from(data, 'base64'), original);
  }
}
