import { createHash, randomUUID } from 'node:crypto';
import { constants } from 'node:fs';
import fs, { lstat, readdir, realpath } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { project, within } from './projects.ts';
import type { Project } from './projects.ts';
import { historicalPath } from './deepseek-harness.ts';
import { assignModel, resolvedModel, sessionModel } from './models.ts';
import type { ReportedModel } from './models.ts';
import { sessionTitle, turnActivity, turnDirectory, turnUpdate } from './turns.ts';
import type { Message, Status, VersionedTurn } from './turns.ts';

const capabilities = { history: true, images: false, activity: true, completion: false };
export const transcriptTools = [
  { id: 'qoder', name: 'Qoder', capabilities },
  { id: 'workbuddy', name: 'WorkBuddy', capabilities },
  { id: 'antigravity', name: 'Google Antigravity', capabilities },
];
export const transcriptHome = (id: string) => path.join(homedir(), id === 'antigravity' ? '.gemini' : `.${id}`);
const antigravityDirs = ['antigravity', 'antigravity-ide'];
export function transcriptRoots(id: string, home = transcriptHome(id)) {
  return id === 'antigravity' && path.basename(home).toLowerCase() === '.gemini'
    ? antigravityDirs.map(dir => path.join(home, dir)) : [home];
}

type Candidate = { home: string; file: string; id: string; rank: number };
type TranscriptSummary = { dirs: string[]; title?: string; updatedAt: string; status: Status; model: ReportedModel };
type Snapshot = TranscriptSummary & { turns: VersionedTurn[]; epoch: string; revision: number };
type ScanRow = { candidate: Candidate; summary: TranscriptSummary };
type Owned = ScanRow & { owner: Project };
type CachedSummary = { stamp: string; summary?: TranscriptSummary; epoch?: string };
type CachedDetail = { stamp: string; snapshot: Snapshot; bytes: number };
type WorkspaceSummary = { dirs: string[]; title?: string };
type WorkBuddySelection = { cwd: string; model: string; updatedAt: string };
type Row = Record<string, unknown>;
const safeId = /^[\w-]{1,128}$/;
const maxBytes = 128 * 1024 * 1024;
const summaryLimit = 8192;
const cachedDetailLimit = 64;
const cachedDetailBytes = 96 * 1024 * 1024;
const empty = (error: unknown) => ['ENOENT', 'ENOTDIR'].includes((error as NodeJS.ErrnoException).code ?? '');
const obj = (value: unknown): Row => typeof value === 'object' && value !== null && !Array.isArray(value) ? value as Row : {};
const str = (value: unknown) => typeof value === 'string' && value.trim() ? value : undefined;
const id = (value: unknown) => typeof value === 'string' && safeId.test(value) ? value : undefined;
const stamp = (s: { dev: bigint; ino: bigint; mtimeNs: bigint; ctimeNs: bigint; size: bigint }) =>
  [s.dev, s.ino, s.mtimeNs, s.ctimeNs, s.size].join(':');

async function entries(dir: string) {
  try {
    const meta = await lstat(dir);
    if (!meta.isDirectory() || meta.isSymbolicLink()) return [];
    return await readdir(dir, { withFileTypes: true });
  } catch (error) {
    if (!empty(error)) throw error;
    return [];
  }
}

async function candidates(toolId: string, home: string): Promise<Candidate[]> {
  const result: Candidate[] = [];
  for (const location of transcriptRoots(toolId, home)) {
    const base = await realpath(location).catch(error => { if (!empty(error)) throw error; });
    if (!base) continue;
    if (toolId === 'antigravity') {
      const brain = path.join(base, 'brain');
      for (const entry of await entries(brain)) {
        if (!entry.isDirectory() || !safeId.test(entry.name)) continue;
        const logs = path.join(brain, entry.name, '.system_generated', 'logs');
        for (const [rank, name] of ['transcript.jsonl', 'transcript_full.jsonl'].entries()) {
          const file = path.join(logs, name);
          if ((await lstat(file).catch(() => undefined))?.isFile()) result.push({ home: base, file, id: entry.name, rank });
        }
      }
      continue;
    }
    const projects = path.join(base, 'projects');
    for (const entry of await entries(projects)) {
      if (!entry.isDirectory()) continue;
      const dir = path.join(projects, entry.name);
      const buckets = toolId === 'qoder' ? [dir, path.join(dir, 'transcript')] : [dir];
      for (const [rank, bucket] of buckets.entries()) {
        for (const item of await entries(bucket)) {
          const nativeId = item.name.endsWith('.jsonl') && id(item.name.slice(0, -6));
          if (item.isFile() && nativeId) result.push({ home: base, file: path.join(bucket, item.name), id: nativeId, rank });
        }
      }
    }
  }
  return result;
}

function candidateIdsByHome(files: Iterable<Candidate>) {
  const homes = new Map<string, Set<string>>();
  for (const { home, id } of files) {
    if (!homes.has(home)) homes.set(home, new Set());
    homes.get(home)!.add(id);
  }
  return homes;
}

function date(value: unknown) {
  const ms = typeof value === 'number' ? value : typeof value === 'string' ? Date.parse(value) : NaN;
  return Number.isFinite(ms) && Math.abs(ms) < 8.64e15 ? new Date(ms).toISOString() : undefined;
}

function displayText(value: unknown, types: string[]) {
  if (typeof value === 'string') return value;
  if (!Array.isArray(value)) return '';
  return value.map(obj).filter(part => types.includes(String(part.type))).map(part => str(part.text) ?? '').join('\n\n');
}

function workBuddyRequest(value: unknown) {
  const reminder = /^\s*<system-reminder\s+data-role=(?:"user-context"|'user-context')\s*>/;
  const parts = Array.isArray(value)
    ? value.map(obj).filter(part => ['input_text', 'output_text', 'text'].includes(String(part.type))).map(part => str(part.text) ?? '')
    : typeof value === 'string' ? [value] : [];
  const [first, ...rest] = parts;
  const prefix = first?.match(reminder);
  if (!prefix) return parts.join('\n\n');

  // WorkBuddy's user-context block precedes the visible query in the first text
  // part. Later image_local_path parts are runtime context for image attachments.
  const query = /<\/system-reminder>\s*<user_query>([\s\S]*)<\/user_query>\s*$/.exec(first!.slice(prefix[0].length));
  const visible = query?.[1].replace(/^\r?\n|\r?\n$/g, '') ?? '';
  return [visible, ...rest.filter(text => !/^\s*<image_local_path>[\s\S]*<\/image_local_path>\s*$/.test(text))]
    .filter(text => text.trim()).join('\n\n');
}

function workspaceUris(value: unknown) {
  if (typeof value !== 'string' || value.length > 64 * 1024) return;
  try {
    const uris: unknown = JSON.parse(value);
    if (!Array.isArray(uris) || !uris.length || uris.length > 32) return;
    const paths = new Set<string>();
    for (const uri of uris) {
      if (typeof uri !== 'string' || !/^file:\/\/\/(?!\/)/i.test(uri) || /[?\\#\x00-\x1f]/.test(uri)) return;
      const url = new URL(uri);
      if (url.hostname) return;
      // Antigravity has used both file:///c:/ and file:///c%3A/ on Windows.
      if (process.platform === 'win32') url.pathname = url.pathname.replace(/^\/([a-z])%3a\//i, '/$1:/');
      const dir = fileURLToPath(url);
      if (!path.isAbsolute(dir) || dir.includes('\0')) return;
      paths.add(path.normalize(dir));
    }
    return [...paths];
  } catch { /* a malformed or non-local workspace URI cannot establish ownership */ }
}

function ownAppDirectory(home: string, value: unknown) {
  if (value == null || value === '') return true;
  if (typeof value !== 'string') return false;
  if (path.isAbsolute(value)) return path.relative(home, value) === '';
  return !/[\\/]/.test(value) && path.relative(home, path.join(path.dirname(home), value)) === '';
}

async function localSqlite<T>(home: string, filename: string, table: string, read: (db: DatabaseSync) => T) {
  const file = path.join(home, filename);
  try {
    for (const suffix of ['', '-wal', '-shm', '-journal']) {
      const candidate = file + suffix;
      try {
        if (!(await lstat(candidate)).isFile() || path.relative(candidate, await realpath(candidate)) !== '') {
          return;
        }
      } catch (error) {
        if (!empty(error)) return;
        if (!suffix) return null;
      }
    }
    const db = new DatabaseSync(file, { readOnly: true, allowExtension: false });
    try {
      db.exec('PRAGMA trusted_schema = OFF');
      const schema = db.prepare('SELECT type FROM sqlite_schema WHERE name = ?').get(table);
      if (schema?.type !== 'table') return;
      return read(db);
    } finally { db.close(); }
  } catch { /* native schema or database unavailable */ }
}

async function antigravityWorkspaces(home: string, ids: Iterable<string>) {
  const rows = await localSqlite(home, 'conversation_summaries.db', 'conversation_summaries', db => {
    const rows = new Map<string, WorkspaceSummary | false>();
    const select = db.prepare(`SELECT title, workspace_uris, parent_conversation_id, app_data_dir
      FROM conversation_summaries WHERE conversation_id = ? LIMIT 2`);
    for (const conversationId of ids) {
      const records = select.all(conversationId);
      if (!records.length) continue;
      const [row] = records;
      const dirs = workspaceUris(row.workspace_uris);
      rows.set(conversationId, records.length === 1 && !row.parent_conversation_id && dirs && ownAppDirectory(home, row.app_data_dir)
        ? { dirs, title: str(row.title)?.trim().slice(0, 100) } : false);
    }
    return rows;
  });
  return { available: rows !== undefined, rows: rows ?? new Map<string, WorkspaceSummary | false>() };
}

async function workBuddySelections(home: string, ids: Iterable<string>) {
  return localSqlite(home, 'workbuddy.db', 'sessions', db => {
    const result = new Map<string, WorkBuddySelection>();
    const select = db.prepare('SELECT cwd, model, updated_at FROM sessions WHERE id = ? LIMIT 2');
    for (const id of ids) {
      const rows = select.all(id);
      if (rows.length !== 1) continue;
      const row = rows[0];
      const cwd = str(row.cwd), model = str(row.model)?.trim();
      const updatedAt = typeof row.updated_at === 'number' && Number.isSafeInteger(row.updated_at) && date(row.updated_at);
      if (cwd && path.isAbsolute(cwd) && model && model.length <= 256 && !/[\x00-\x1f]/.test(model) && updatedAt) {
        result.set(id, { cwd: path.normalize(cwd), model, updatedAt });
      }
    }
    return result;
  });
}

function applyWorkBuddySelection(summary: TranscriptSummary, selection?: WorkBuddySelection): TranscriptSummary {
  if (!selection || selection.updatedAt < summary.updatedAt ||
      !summary.dirs.some(dir => path.relative(dir, selection.cwd) === '')) return summary;
  const sameChoice = summary.model.modelSource === 'selected' &&
    summary.model.modelId?.toLowerCase() === selection.model.toLowerCase();
  return { ...summary, updatedAt: selection.updatedAt,
    model: sessionModel(selection.model, sameChoice ? summary.model.actualModelId : undefined) };
}

function applyWorkspace<T extends TranscriptSummary>(value: T, lookup: Awaited<ReturnType<typeof antigravityWorkspaces>>, id: string): T | undefined {
  if (!lookup.available) return;
  const registered = lookup.rows.get(id);
  if (registered === false || (registered && value.dirs.some(dir => !registered.dirs.some(root => within(root, dir))))) return;
  if (!registered) return value;
  return { ...value, dirs: [...new Set([...registered.dirs, ...value.dirs])], title: registered.title ?? value.title };
}

function parse(tool: string, nativeId: string, source: string, fallback: string): Snapshot | undefined {
  let updatedAt = '', title: string | undefined, selected: unknown, actual: unknown;
  const dirs = new Set<string>();
  const turns: VersionedTurn[] = [];
  const seen = new Set<string>();
  const qoderParents = new Map<string, VersionedTurn>();
  let current: VersionedTurn | undefined;
  function directory(value: unknown) {
    if (typeof value === 'string' && path.isAbsolute(value) && dirs.size < 33) dirs.add(path.normalize(value));
  }
  function message(role: Message['role'], key: string, text: string, at: string, status: Status, final: boolean,
    reply: ReportedModel = {}, target = current) {
    if (!text.trim() || seen.has(key)) return;
    seen.add(key);
    if (role === 'user' || !target) {
      current = { id: key, order: turns.length, updatedAt: at, status: 'unknown', messages: [], revision: 1 };
      turns.push(current);
      target = current;
    }
    target.updatedAt = at;
    target.status = status;
    target.messages.push({ id: key, role, text, phase: role === 'user' ? 'request' : final ? 'final' : 'progress', ...reply });
    if (tool !== 'qoder') assignModel(target, sessionModel(selected, actual));
    return target;
  }
  function evidence(nextSelected: unknown, nextActual?: unknown) {
    const choice = str(nextSelected)?.slice(0, 256), reported = str(nextActual)?.slice(0, 256);
    if (choice) {
      selected = choice;
      actual = reported;
    } else if (reported) {
      actual = reported;
    }
  }
  for (const [index, line] of source.replace(/^\uFEFF/, '').split('\n').entries()) {
    let row: Row;
    try { row = obj(JSON.parse(line)); } catch { continue; }
    if (tool === 'antigravity') {
      if (row.conversationId !== undefined && row.conversationId !== nativeId) return;
      directory(row.cwd);
      if (Array.isArray(row.workspacePaths)) row.workspacePaths.forEach(directory);
      const at = date(row.created_at) ?? fallback;
      const step = Number.isSafeInteger(row.step_index) ? row.step_index : index;
      const content = str(row.content) ?? '';
      if (row.source === 'USER_EXPLICIT' && row.type === 'USER_INPUT') {
        actual = undefined;
        const wrapped = content.startsWith('<USER_REQUEST>') && content.indexOf('</USER_REQUEST>');
        const prompt = typeof wrapped === 'number' && wrapped >= 0 ? content.slice(14, wrapped) : content;
        message('user', `step-${step}`, prompt, at, 'unknown', false);
        updatedAt = at;
      } else if (row.source === 'MODEL' && row.type === 'PLANNER_RESPONSE') {
        const reported = row.status === 'DONE' ? resolvedModel(row.model) : {};
        actual = reported.actualModelId;
        const final = row.status === 'DONE' && (!Array.isArray(row.tool_calls) || row.tool_calls.length === 0);
        message('assistant', `step-${step}`, content, at, final ? 'completed' : 'unknown', final, reported);
        updatedAt = at;
      }
      continue;
    }
    if (row.sessionId !== nativeId || row.isSidechain === true) continue;
    directory(row.cwd);
    const at = date(row.timestamp) ?? fallback;
    if (tool === 'qoder') {
      const native = obj(row.message);
      const uuid = id(row.uuid), parent = id(row.parentUuid);
      const owner = parent && qoderParents.get(parent);
      if (uuid && owner && !qoderParents.has(uuid)) qoderParents.set(uuid, owner);
      if (row.type === 'workspace-directories' && Array.isArray(row.directories)) row.directories.forEach(directory);
      if (row.type === 'runtime-config') {
        if (str(row.model) && row.model !== selected) evidence(row.model);
        if (at > updatedAt) updatedAt = at;
      }
      if (row.type === 'user' && native.role === 'user' && row.isMeta !== true) {
        const content = displayText(native.content, ['text']);
        if (content.trim()) {
          const turn = message('user', 'm-' + (uuid ?? index), content, at, 'unknown', false);
          if (!turn) continue;
          if (uuid) qoderParents.set(uuid, turn);
          evidence(row.businessModelKey);
          actual = undefined;
          assignModel(turn, sessionModel(selected));
          if (at > updatedAt) updatedAt = at;
        }
      } else if (row.type === 'assistant' && native.role === 'assistant' && row.isMeta !== true) {
        // Official extension transcripts can omit parent links. A supplied link
        // that cannot reach an admitted prompt gives no reply-model evidence.
        const target = typeof row.parentUuid === 'string' ? owner || undefined : current;
        if (row.isApiErrorMessage === true) {
          if (target) target.status = 'failed';
          if (at > updatedAt) updatedAt = at;
          continue;
        }
        const nativeModel = str(native.model);
        const tier = /^(?:auto|smart routing|ultimate|fast|efficient|performance|lite)$/i.test(nativeModel?.trim() ?? '');
        const reported = !tier && (target || typeof row.parentUuid !== 'string') ? resolvedModel(nativeModel) : {};
        const final = ['end_turn', 'stop_sequence'].includes(String(native.stop_reason));
        const status: Status = final ? 'completed' : 'unknown';
        const written = message('assistant', 'm-' + (uuid ?? index), displayText(native.content, ['text']), at, status,
          final, reported, target ?? current);
        const turn = target ?? (typeof row.parentUuid !== 'string' ? written : undefined);
        if (turn) {
          if (uuid) qoderParents.set(uuid, turn);
          if (turn.messages.at(-1)?.role === 'assistant' && final) {
            turn.messages.at(-1)!.phase = 'final';
            turn.status = status;
          }
          const choice = turn.modelSource === 'selected' ? turn.modelId : !target ? selected : undefined;
          assignModel(turn, sessionModel(choice, reported.actualModelId));
          if (turn === current && choice === selected) actual = reported.actualModelId;
        }
        if (at > updatedAt) updatedAt = at;
      }
    } else if (row.type === 'ai-title') {
      title = str(row.aiTitle)?.trim().slice(0, 100) ?? title;
    } else if (row.type === 'message' && (row.role === 'user' || row.role === 'assistant')) {
      const provider = obj(row.providerData);
      if (provider.isMeta === true || provider.isCompacted === true || provider.isCompactInternal === true || provider.isSummary === true) continue;
      const content = row.role === 'user' ? workBuddyRequest(row.content) : displayText(row.content, ['input_text', 'output_text', 'text']);
      const status: Status = row.status === 'completed' ? 'completed' : provider.error ? 'failed' :
        row.status === 'in_progress' ? 'lastRunning' : 'unknown';
      if (row.role === 'user') actual = undefined;
      const reported = row.role === 'assistant' && !provider.error && status === 'completed' ? resolvedModel(provider.model) : {};
      if (row.role === 'assistant') {
        evidence(provider.requestModelId);
        actual = reported.actualModelId;
      }
      message(row.role, 'm-' + (id(row.id) ?? index), content, at, row.role === 'user' ? 'unknown' : status, status === 'completed', reported);
      updatedAt = at;
    }
  }
  if (!turns.length || dirs.size > 32) return;
  const initial = turns.find(turn => turn.messages[0]?.role === 'user')?.messages[0]?.text;
  title ??= initial?.split(/\r?\n/).find(line => line.trim())?.trim().slice(0, 100);
  return { dirs: [...dirs], title, updatedAt: updatedAt || fallback, model: sessionModel(selected, actual),
    status: turns.at(-1)?.status ?? 'unknown', turns, epoch: randomUUID(), revision: 1 };
}

export class TranscriptIndex {
  #summaries = new Map<string, CachedSummary>();
  #details = new Map<string, CachedDetail>();
  #detailBytes = 0;
  #scanPending?: Promise<ScanRow[]>;
  #readPending = new Map<string, Promise<Snapshot | undefined>>();
  readonly #tool: string;
  readonly #home: string;
  constructor(tool: string, home: string) {
    this.#tool = tool;
    this.#home = home;
  }

  scan() {
    return this.#scanPending ??= this.#scan().finally(() => { this.#scanPending = undefined; });
  }

  async #scan() {
    const files = await candidates(this.#tool, this.#home);
    const live = new Set(files.map(file => file.file));
    for (const file of this.#summaries.keys()) if (!live.has(file)) this.#summaries.delete(file);
    for (const file of this.#details.keys()) if (!live.has(file)) this.#dropDetail(file);
    const workspaces = new Map<string, Awaited<ReturnType<typeof antigravityWorkspaces>>>();
    if (this.#tool === 'antigravity') {
      for (const [home, ids] of candidateIdsByHome(files)) workspaces.set(home, await antigravityWorkspaces(home, ids));
    }
    const rows: ScanRow[] = [];
    for (let i = 0; i < files.length; i += 8) {
      const loaded = await Promise.all(files.slice(i, i + 8).map(async candidate => {
        const metadata = await this.read(candidate, false).catch(() => undefined);
        const lookup = workspaces.get(candidate.home);
        const summary = metadata && lookup ? applyWorkspace(metadata, lookup, candidate.id) : metadata;
        return summary && { candidate, summary };
      }));
      for (const row of loaded) if (row) rows.push(row);
    }
    return rows;
  }

  #dropDetail(file: string) {
    const cached = this.#details.get(file);
    if (cached) this.#detailBytes -= cached.bytes;
    this.#details.delete(file);
  }

  #rememberDetail(file: string, key: string, snapshot: Snapshot, bytes: number) {
    this.#dropDetail(file);
    if (bytes > cachedDetailBytes) return;
    this.#details.set(file, { stamp: key, snapshot, bytes });
    this.#detailBytes += bytes;
    while (this.#detailBytes > cachedDetailBytes || this.#details.size > cachedDetailLimit) {
      this.#dropDetail(this.#details.keys().next().value!);
    }
  }

  async read(candidate: Candidate, detail: true): Promise<Snapshot | undefined>;
  async read(candidate: Candidate, detail: false): Promise<TranscriptSummary | undefined>;
  async read(candidate: Candidate, detail: boolean) {
    // Never follow log entries outside the canonical source root.
    const resolved = await realpath(candidate.file);
    if (!within(candidate.home, resolved) || path.relative(resolved, candidate.file)) return;
    const meta = await lstat(resolved, { bigint: true });
    if (!meta.isFile() || meta.size > BigInt(maxBytes)) return;
    const key = stamp(meta);
    const cached = this.#summaries.get(resolved);
    const existing = cached?.stamp === key ? cached : undefined;
    if (existing && (!detail || !existing.summary)) return existing.summary;
    const body = this.#details.get(resolved);
    if (detail && body?.stamp === key) {
      this.#details.delete(resolved);
      this.#details.set(resolved, body);
      return body.snapshot;
    }
    const pendingKey = JSON.stringify([resolved, key]);
    let pending = this.#readPending.get(pendingKey);
    if (!pending) {
      pending = this.#load(candidate, resolved, key, Number(meta.size), meta.mtime.toISOString(), existing?.epoch)
        .finally(() => this.#readPending.delete(pendingKey));
      this.#readPending.set(pendingKey, pending);
    }
    const snapshot = await pending;
    if (detail) return snapshot;
    const summary = this.#summaries.get(resolved);
    return summary?.stamp === key ? summary.summary : undefined;
  }

  async #load(candidate: Candidate, resolved: string, key: string, bytes: number, fallback: string, epoch?: string) {
    const fd = await fs.open(resolved, constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0));
    try {
      if (stamp(await fd.stat({ bigint: true })) !== key) return;
      const buffer = Buffer.alloc(bytes);
      let offset = 0;
      while (offset < buffer.length) {
        const { bytesRead } = await fd.read(buffer, offset, buffer.length - offset, offset);
        if (!bytesRead) return;
        offset += bytesRead;
      }
      if (stamp(await fd.stat({ bigint: true })) !== key || stamp(await lstat(resolved, { bigint: true })) !== key) return;
      const snapshot = parse(this.#tool, candidate.id, buffer.toString('utf8'), fallback);
      let summary: TranscriptSummary | undefined;
      if (snapshot) {
        const { dirs, title, status, updatedAt, model } = snapshot;
        summary = { dirs, title, status, updatedAt, model };
        if (epoch) snapshot.epoch = epoch;
        this.#rememberDetail(resolved, key, snapshot, bytes);
      } else this.#dropDetail(resolved);
      this.#summaries.delete(resolved);
      this.#summaries.set(resolved, { stamp: key, summary, epoch: snapshot?.epoch });
      if (this.#summaries.size > summaryLimit) this.#summaries.delete(this.#summaries.keys().next().value!);
      return snapshot;
    } finally { await fd.close(); }
  }
}

const workspaceIdentity = (dir: string) => historicalPath(dir, true);

export async function discoverTranscriptProjects(tool: string, home: string, index = new TranscriptIndex(tool, home)): Promise<Project[]> {
  const entries = await index.scan();
  const roots = new Map<string, Project>();
  for (const { summary } of entries) {
    // A transcript spanning multiple independent workspaces requires a scope
    // that authorizes all of them. Preview only independent single-workspace roots.
    const resolved = await Promise.all(summary.dirs.map(workspaceIdentity));
    if (!resolved.length || resolved.some(dir => !dir)) continue;
    const root = resolved.find(dir => resolved.every(other => within(dir!, other!)));
    if (root) {
      const owner = project(root);
      roots.set(owner.id, owner);
    }
  }
  return [...roots.values()];
}

export class LocalTranscriptSessions {
  status: 'indexing' | 'ready' | 'unavailable' = 'indexing';
  readonly #tool: typeof transcriptTools[number];
  readonly #projects: Project[];
  readonly #selected?: ReadonlySet<string>;
  readonly #index: TranscriptIndex;
  #owned = new Map<string, Owned>();
  #pending?: Promise<void>;

  constructor(tool: string, home: string, projects: Project[], index = new TranscriptIndex(tool, home),
    selected?: readonly string[]) {
    const descriptor = transcriptTools.find(item => item.id === tool);
    if (!descriptor) throw new Error('不支持读取此工具的会话。');
    this.#tool = descriptor;
    this.#projects = [...projects].sort((a, b) => b.root.length - a.root.length);
    this.#index = index;
    this.#selected = selected && new Set(selected);
  }

  async #owner(snapshot: TranscriptSummary, roots?: Map<string, Promise<string | undefined>>) {
    let owner: Project | undefined;
    for (const dir of snapshot.dirs) {
      if (roots && !roots.has(dir)) roots.set(dir, workspaceIdentity(dir));
      const resolved = await (roots?.get(dir) ?? workspaceIdentity(dir));
      const project = resolved && this.#projects.find(p => within(p.root, resolved));
      // A junction pointing into an authorized root is insufficient when its
      // lexical path belongs to another project.
      if (!project || this.#projects.find(p => within(p.root, dir))?.id !== project.id ||
          (owner && owner.id !== project.id)) return;
      owner = project;
    }
    return owner;
  }

  #key(projectId: string, sessionId: string) { return projectId + '/' + sessionId; }
  #sessionId(candidate: Candidate) {
    if (this.#tool.id !== 'antigravity') return candidate.id;
    // App and IDE can each have their own file under the same conversation UUID.
    const home = process.platform === 'win32' ? candidate.home.toLowerCase() : candidate.home;
    return createHash('sha256').update(home).update('\0').update(candidate.id).digest('hex').slice(0, 40);
  }

  refresh() {
    return this.#pending ??= this.#scan().catch(() => {
      this.#owned.clear();
      this.status = 'unavailable';
    }).finally(() => { this.#pending = undefined; });
  }

  async #scan() {
    const next = new Map<string, Owned>();
    const roots = new Map<string, Promise<string | undefined>>();
    for (const { candidate, summary } of await this.#index.scan()) {
      const owner = await this.#owner(summary, roots);
      if (!owner || (this.#selected && !this.#selected.has(owner.id))) continue;
      const key = this.#key(owner.id, this.#sessionId(candidate));
      const existing = next.get(key);
      if (!existing || summary.updatedAt > existing.summary.updatedAt ||
          (summary.updatedAt === existing.summary.updatedAt && candidate.rank > existing.candidate.rank)) {
        next.set(key, { candidate, summary, owner });
      }
    }
    if (this.#tool.id === 'workbuddy' && next.size) {
      const byHome = candidateIdsByHome(Array.from(next.values(), entry => entry.candidate));
      const selections = new Map<string, Awaited<ReturnType<typeof workBuddySelections>>>();
      for (const [home, ids] of byHome) selections.set(home, await workBuddySelections(home, ids));
      for (const entry of next.values()) {
        entry.summary = applyWorkBuddySelection(entry.summary, selections.get(entry.candidate.home)?.get(entry.candidate.id));
      }
    }
    this.#owned = next;
    this.status = 'ready';
  }

  list() {
    return [...this.#owned.values()].map(({ candidate, summary, owner }) => ({
      id: this.#sessionId(candidate), tool: this.#tool, source: this.#tool.id + '-local',
      projectId: owner.id, project: owner.name, ...sessionTitle(summary.title),
      updatedAt: summary.updatedAt, status: summary.status, ...summary.model,
    })).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
  }

  async #session(projectId: string, sessionId: string) {
    const entry = this.#owned.get(this.#key(projectId, sessionId));
    if (!entry) return;
    const { candidate } = entry;
    let snapshot = await this.#index.read(candidate, true).catch(() => undefined);
    if (snapshot && this.#tool.id === 'antigravity') {
      snapshot = applyWorkspace(snapshot, await antigravityWorkspaces(candidate.home, [candidate.id]), candidate.id);
    }
    return snapshot && (await this.#owner(snapshot))?.id === projectId ? snapshot : undefined;
  }

  async detail(projectId: string, sessionId: string, { after, before, around }: {
    after?: string; before?: string; around?: string;
  } = {}) {
    const snapshot = await this.#session(projectId, sessionId);
    if (snapshot) return turnUpdate(snapshot, after, before, around);
  }

  async activity(projectId: string, sessionId: string) {
    const snapshot = await this.#session(projectId, sessionId);
    if (snapshot) return turnActivity(snapshot.turns);
  }

  async directory(projectId: string, sessionId: string, before?: number) {
    const snapshot = await this.#session(projectId, sessionId);
    if (snapshot) return turnDirectory(snapshot.turns, before);
  }

  async attachment(_project: string, _id: string, _attachment: string, _original: boolean) {
    return undefined;
  }
}
