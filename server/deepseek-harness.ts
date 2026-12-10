import { createHash, randomUUID } from 'node:crypto';
import { constants } from 'node:fs';
import { lstat, open, readdir, realpath } from 'node:fs/promises';
import path from 'node:path';
import { setImmediate as yieldThread } from 'node:timers/promises';
import { zstdDecompressSync } from 'node:zlib';
import { digest, renderImageBuffer } from './images.ts';
import { assignModel, resolvedModel, sessionModel } from './models.ts';
import type { ReportedModel } from './models.ts';
import { project, within } from './projects.ts';
import type { Project } from './projects.ts';
import { sessionTitle, turnActivity, turnDirectory, turnUpdate } from './turns.ts';
import type { Content, Message, Status, Turn, VersionedTurn } from './turns.ts';

export const deepSeekTool = {
  id: 'deepseek-harness', name: 'DeepSeek Harness', defaultModelFamily: 'deepseek',
  capabilities: { history: true, images: true, activity: true, completion: true },
};
export class DeepSeekHarnessUnavailable extends Error {}

type Json = Record<string, unknown>;
const obj = (v: unknown): Json => v && typeof v === 'object' && !Array.isArray(v) ? v as Json : {};
const time = (v: unknown) => typeof v === 'number' && Number.isSafeInteger(v) && Math.abs(v) < 8.64e15
  ? new Date(v).toISOString() : '';
const int = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v) && v >= 0;
const idPattern = /^[\w-]{1,128}$/;
const logLimit = 96 * 1024 * 1024, decodedLimit = 192 * 1024 * 1024;
const headerLimit = 64 * 1024, imageLimit = 24 * 1024 * 1024;
type Candidate = { file: string; generation: number; zipped: boolean; id: string };
type Header = { id: string; cwd: string; createdAt: string; seeded: boolean };
export const HARNESS_UNGROUPED_ID = 'd5a000000000000000000001';
type Group = Project & { kind: 'workspace' | 'ungrouped' | 'directory'; virtual?: true };
const ungrouped: Group = { id: HARNESS_UNGROUPED_ID, name: '未分组', root: '', parent: 'DeepSeek Harness', kind: 'ungrouped', virtual: true };
type Registry = { groups: Group[]; membership: Map<string, Group | null>; archived: Set<string>; stamp: string };
type Index = Candidate & { project: Project; stamp: string; summary: ReturnType<typeof summary> };
type Data = ReturnType<typeof parse>;
type Revision = { epoch: string; revision: number; turns: { id: string; hash: string; revision: number }[] };

async function directory(file: string) {
  try {
    return (await lstat(file)).isDirectory() && path.relative(file, await realpath(file)) === '';
  } catch { return false; }
}

// A registered workspace's old disk need not be attached to replay its journal.
// Do not read workspace contents. Check the nearest existing ancestor to keep
// junctions and symlinks out of both active and historical path identities.
export async function historicalPath(raw: string, localOnly = false) {
  if (!path.isAbsolute(raw)) return;
  if (process.platform === 'win32') {
    // A registered network share is only an identity here. Never connect to it
    // (or probe a device namespace) to open a transcript stored on this PC.
    if (/^[\\/]{2}[?.][\\/]/.test(raw)) return;
    if (/^[\\/]{2}[^\\/]+[\\/][^\\/]+/.test(raw)) return localOnly ? undefined : path.normalize(raw);
    if (!/^[a-z]:[\\/]/i.test(raw)) return;
  }
  const normalized = path.resolve(raw);
  let parent = normalized;
  for (;;) {
    try {
      if (!(await lstat(parent)).isDirectory() || path.relative(parent, await realpath(parent)) !== '') return;
      return normalized;
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') return;
      const up = path.dirname(parent);
      if (up === parent) return localOnly ? undefined : normalized;
      parent = up;
    }
  }
}

// All file paths originate in a fixed store layout or a verified content hash.
// Reject junctions/symlinks in any component and check that the file opened
// is still the same inode and revision before returning any bytes to a caller.
async function fingerprint(file: string) {
  try {
    const st = await lstat(file, { bigint: true });
    if (!st.isFile() || path.relative(file, await realpath(file)) !== '') return;
    return [st.dev, st.ino, st.size, st.mtimeNs, st.ctimeNs].join(':');
  } catch { return undefined; }
}

async function read(file: string, limit: number, prefix = false) {
  const stamp = await fingerprint(file);
  if (!stamp) return;
  const fd = await open(file, constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0)).catch(() => undefined);
  if (!fd) return;
  try {
    const st = await fd.stat({ bigint: true });
    if ([st.dev, st.ino, st.size, st.mtimeNs, st.ctimeNs].join(':') !== stamp || (!prefix && st.size > BigInt(limit))) return;
    const data = Buffer.allocUnsafe(Number(st.size > BigInt(limit) ? BigInt(limit) : st.size));
    let pos = 0;
    while (pos < data.length) {
      const chunk = await fd.read(data, pos, data.length - pos, pos);
      if (!chunk.bytesRead) return;
      pos += chunk.bytesRead;
    }
    if (stamp === await fingerprint(file)) return { data, stamp };
  } finally { await fd.close(); }
}

async function registry(home: string): Promise<Registry | undefined> {
  const file = path.resolve(home, 'storages', 'workspace.json');
  try { await lstat(file); } catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT') return;
    throw new DeepSeekHarnessUnavailable();
  }
  const raw = await read(file, 8 * 1024 * 1024);
  if (!raw) throw new DeepSeekHarnessUnavailable();
  const doc = obj(JSON.parse(raw.data.toString('utf8')));
  const global = obj(doc.global), table = obj(obj(doc.tables).workspaces);
  const archived = global.archivedSessionIds ?? [];
  if (!Array.isArray(global.workspaceIds) || !Array.isArray(archived) || archived.some(id => typeof id !== 'string')) {
    throw new DeepSeekHarnessUnavailable();
  }
  const groups: Group[] = [], membership = new Map<string, Group | null>();
  const paths = new Set<string>();
  for (const key of global.workspaceIds) {
    if (typeof key !== 'string' || !Object.hasOwn(table, key)) throw new DeepSeekHarnessUnavailable();
    const entry = obj(table[key]);
    if (typeof entry.path !== 'string' || !Array.isArray(entry.sessionIds)) throw new DeepSeekHarnessUnavailable();
    const root = await historicalPath(entry.path);
    const group: Group | null = root ? {
      ...project(root), name: typeof entry.title === 'string' && entry.title.trim() ? entry.title.trim() : path.basename(root) || root,
      kind: 'workspace',
    } : null;
    if (group) {
      if (paths.has(group.id) || group.id === HARNESS_UNGROUPED_ID) throw new DeepSeekHarnessUnavailable();
      paths.add(group.id); groups.push(group);
    }
    for (const id of entry.sessionIds) {
      if (typeof id !== 'string' || !idPattern.test(id)) throw new DeepSeekHarnessUnavailable();
      // An ambiguous or unsafe registration must not spill into the ungrouped account.
      membership.set(id, membership.has(id) ? null : group);
    }
  }
  return { groups, membership, archived: new Set(archived), stamp: raw.stamp };
}

async function latest(dir: string): Promise<Candidate | undefined> {
  const id = path.basename(dir);
  if (!idPattern.test(id) || !await directory(dir)) return;
  let best: Candidate | undefined;
  let ambiguous = false;
  for (const item of await readdir(dir, { withFileTypes: true })) {
    const m = /^session(?:\.v([1-9]\d*))?\.jsonl(\.zstd)?$/.exec(item.name);
    if (!m) continue;
    const generation = Number(m[1] ?? 0);
    if (!best || generation > best.generation) {
      best = { file: path.join(dir, item.name), generation, zipped: !!m[2], id };
      ambiguous = false;
    } else if (generation === best.generation) ambiguous = true;
  }
  // A newer physical generation supersedes the old one, even when a reader
  // does not yet understand it. Never silently resurrect an old export.
  return !ambiguous && best && best.generation <= 4 ? best : undefined;
}

async function* candidates(home: string) {
  const root = path.resolve(home, 'sessions');
  if (!await directory(root)) throw new DeepSeekHarnessUnavailable();
  for (const bucket of await readdir(root, { withFileTypes: true })) {
    const dir = path.join(root, bucket.name);
    if (!bucket.isDirectory() || !await directory(dir)) continue;
    for (const item of await readdir(dir, { withFileTypes: true }).catch(() => [])) {
      if (!item.isDirectory()) continue;
      const next = await latest(path.join(dir, item.name)).catch(() => undefined);
      if (next) yield next;
    }
  }
}

// A durable append is a complete Zstandard frame, including its optional
// checksum. Node can return partial decoded bytes for a truncated last frame.
function frameEnd(bytes: Buffer, start: number): number | undefined {
  if (bytes.length - start < 5) return;
  if (bytes.readUInt32LE(start) !== 0xfd2fb528) throw new Error('Invalid Zstandard frame');
  const descriptor = bytes[start + 4];
  if (descriptor & 0x18) throw new Error('Invalid Zstandard header');
  const single = Boolean(descriptor & 0x20), sizeFlag = descriptor >>> 6;
  let pos = start + 5 + (single ? 0 : 1) + [0, 1, 2, 4][descriptor & 3] +
    [single ? 1 : 0, 2, 4, 8][sizeFlag];
  for (;;) {
    if (pos + 3 > bytes.length) return;
    const block = bytes.readUIntLE(pos, 3), kind = (block >>> 1) & 3;
    if (kind === 3) throw new Error('Invalid Zstandard block');
    pos += 3 + (kind === 1 ? 1 : block >>> 3);
    if (block & 1) {
      if (descriptor & 4) pos += 4;
      return pos <= bytes.length ? pos : undefined;
    }
  }
}

async function header(c: Candidate, historical = false) {
  const source = await read(c.file, headerLimit, true);
  if (!source) return;
  try {
    const end = c.zipped ? frameEnd(source.data, 0) : source.data.length;
    if (end === undefined) return;
    const bytes = c.zipped ? zstdDecompressSync(source.data.subarray(0, end), { maxOutputLength: headerLimit }) : source.data;
    const nl = bytes.indexOf(10);
    if (nl < 0) return;
    const h = obj(JSON.parse(bytes.toString('utf8', 0, nl)));
    if (h.type !== 'session' || h.version !== c.generation || h.id !== c.id || typeof h.cwd !== 'string' ||
        !path.isAbsolute(h.cwd) || h.origin === 'subagent' || (typeof h.delegationDepth === 'number' && h.delegationDepth > 0)) return;
    const cwd = historical ? await historicalPath(h.cwd) : await directory(h.cwd) ? await realpath(h.cwd) : undefined;
    if (!cwd) return;
    return { head: { id: c.id, cwd, createdAt: time(h.createdAt), seeded: h.isSeeded === true || typeof h.parentSession === 'string' }, stamp: source.stamp };
  } catch { return undefined; }
}

export async function discoverDeepSeekProjects(home: string): Promise<string[]> {
  const roots = new Set<string>();
  try {
    for await (const c of candidates(home)) {
      const source = await header(c);
      if (source) roots.add(source.head.cwd);
    }
  } catch { /* An uninstalled or unavailable store has no discoverable projects. */ }
  return [...roots].sort((a, b) => a.localeCompare(b));
}

function registeredGroup(state: Registry, h: Header): Group | undefined {
  if (state.archived.has(h.id)) return;
  if (!state.membership.has(h.id)) return ungrouped;
  const group = state.membership.get(h.id);
  return group && path.relative(group.root, h.cwd) === '' ? group : undefined;
}

export async function discoverDeepSeekGroups(home: string): Promise<Group[]> {
  const state = await registry(home);
  if (!state) return (await discoverDeepSeekProjects(home)).map(root => ({ ...project(root), kind: 'directory' }));
  return [...state.groups, ungrouped];
}

async function* rows(data: Buffer, zipped: boolean) {
  let pos = 0, total = 0, lastYield = performance.now(), first = true;
  while (pos < data.length) {
    let block: Buffer;
    if (zipped) {
      const end = frameEnd(data, pos);
      if (end === undefined) break;
      block = zstdDecompressSync(data.subarray(pos, end), { maxOutputLength: Math.max(1, decodedLimit - total) });
      pos = end;
    } else { block = data; pos = data.length; }
    total += block.length;
    if (total > decodedLimit) throw new Error('Session exceeds decode budget');
    let start = 0, end: number;
    while ((end = block.indexOf(10, start)) >= 0) {
      if (first) first = false;
      else if (end > start) yield obj(JSON.parse(block.toString('utf8', start, end)));
      start = end + 1;
      if (performance.now() - lastYield > 12) { await yieldThread(); lastYield = performance.now(); }
    }
    if (zipped && start !== block.length) throw new Error('Incomplete JSONL frame');
  }
}

function parse() {
  return {
    turns: [] as Turn[], images: new Map<string, string>(), title: '', updatedAt: '', lastPromptAt: '',
    model: {} as ReportedModel,
  };
}

async function projectLog(source: Buffer, c: Candidate, h: Header) {
  let parsed = parse();
  const byNumber = new Map<number, Turn>();
  let active: Turn | undefined, seeded = h.seeded;
  const selections = new Map<Turn, string>();
  const actuals = new Map<Turn, string>();
  parsed.updatedAt = h.createdAt;
  for await (const row of rows(source, c.zipped)) {
    if (h.seeded && row.type === 'session/end-seed' && obj(row.data).inherited === true) {
      // Nested forks may contain earlier inherited boundaries. Only content
      // after the final marked boundary belongs to the current session.
      seeded = false; parsed = parse(); parsed.updatedAt = h.createdAt; byNumber.clear(); active = undefined;
      selections.clear(); actuals.clear();
      continue;
    }
    if (seeded) continue;
    const d = obj(row.data), when = time(row.time);
    if (row.type === 'user/message' && obj(d.source).kind === 'user' && when) parsed.lastPromptAt = when;
    if (row.type === 'session/title' && typeof d.title === 'string') {
      parsed.title = d.title.trim(); continue;
    }
    if (row.type === 'turn/start' && int(d.turn) && !byNumber.has(d.turn)) {
      active = { id: 'turn-'+d.turn, order: parsed.turns.length, status: 'lastRunning', updatedAt: when, messages: [] };
      byNumber.set(d.turn, active); parsed.turns.push(active);
      if (when) parsed.updatedAt = when;
      continue;
    }
    const turn = int(d.turn) ? byNumber.get(d.turn) : active;
    if (!turn) continue;
    let message: Message | undefined;
    if (row.type === 'request/context' && typeof d.model === 'string') {
      if (d.model.trim()) {
        selections.set(turn, d.model);
        if (!actuals.has(turn)) assignModel(turn, sessionModel(d.model));
      }
      continue;
    }
    if (row.type === 'turn/end') {
      const end: Record<string, Status> = { completed: 'completed', interrupted: 'interrupted', aborted: 'interrupted', error: 'failed' };
      const reason = obj(d.reason).kind;
      turn.status = typeof reason === 'string' && Object.hasOwn(end, reason) ? end[reason] : 'unknown';
      if (turn.status === 'completed' && turn.messages.at(-1)?.role === 'assistant') turn.messages.at(-1)!.phase = 'final';
      if (turn === active) active = undefined;
    } else if (row.type === 'user/message' && row.surfaceOp === 'append' && d.role === 'user' && obj(d.source).kind === 'user' && Array.isArray(d.content)) {
      const content: Content[] = [];
      for (const p of d.content.map(obj)) {
        if (p.type === 'text' && typeof p.text === 'string') content.push({ type: 'text', text: p.text });
        if (p.type !== 'image') continue;
        const ref = obj(p.attachment);
        const hash = typeof ref.attachmentId === 'string' && /^sha256:([a-f0-9]{64})$/.exec(ref.attachmentId)?.[1];
        if (!hash || typeof ref.mediaType !== 'string' || !/^image\/(png|jpe?g|gif|webp)$/i.test(ref.mediaType)) continue;
        const attachment = digest(JSON.stringify([c.id, hash])).slice(0, 40);
        parsed.images.set(attachment, hash);
        content.push({ type: 'image', id: attachment, available: true });
      }
      if (!content.length) continue;
      message = { id: 'user-'+row.seq, role: 'user', phase: 'request',
        text: content.filter(p => p.type === 'text').map(p => p.text).join('\n'), content };
    } else if (row.type === 'assistant/message' && row.surfaceOp === 'append') {
      const m = obj(d.message), origin = obj(m.source);
      if (m.role !== 'assistant' || origin.kind !== 'model' || !Array.isArray(m.content)) continue;
      const model = resolvedModel(origin.model);
      if (model.actualModelId) actuals.set(turn, model.actualModelId);
      else actuals.delete(turn);
      assignModel(turn, model.actualModelId ? model : sessionModel(selections.get(turn)));
      const text = m.content.map(obj).filter(p => p.type === 'text' && typeof p.text === 'string').map(p => p.text).join('\n');
      if (!text) continue;
      message = { id: 'assistant-'+row.seq, role: 'assistant', phase: 'progress', text, ...model };
    } else continue;
    if (message && int(row.seq)) turn.messages.push(message);
    if (when) parsed.updatedAt = turn.updatedAt = when;
  }
  const recent = parsed.turns.findLast(turn => selections.has(turn) || actuals.has(turn));
  if (recent) parsed.model = sessionModel(selections.get(recent), actuals.get(recent));
  return parsed;
}

function summary(h: Header, p: Project, data: Data, desktop: boolean) {
  const title = data.title || (data.turns.length ? path.basename(h.cwd) || h.id : undefined);
  const sidebarTime = h.createdAt >= data.lastPromptAt ? h.createdAt : data.lastPromptAt;
  return { id: h.id, tool: deepSeekTool, source: 'deepseek-harness-local', projectId: p.id, project: p.name,
    ...sessionTitle(title, 'new'), updatedAt: desktop ? sidebarTime : data.updatedAt,
    status: data.turns.at(-1)?.status ?? 'unknown', ...data.model };
}

export class DeepSeekHarnessSessions {
  readonly #home: string;
  readonly #projects: Project[];
  readonly #registryGroups: boolean;
  #registryStamp?: string;
  #index = new Map<string, Index>();
  #hot = new Map<string, { stamp: string; data: Data }>();
  #versions = new Map<string, Revision>();
  #refresh?: Promise<void>;
  status: 'indexing' | 'ready' | 'unavailable' = 'indexing';

  constructor(home: string, projects: Project[], options: {registryGroups?: boolean} = {}) {
    this.#home = path.resolve(home);
    this.#registryGroups = options.registryGroups === true;
    this.#projects = projects.filter(p => this.#registryGroups || (p.root !== '' && p.id !== HARNESS_UNGROUPED_ID))
      .sort((a, b) => b.root.length - a.root.length);
  }

  async #state() {
    if (!this.#registryGroups) return;
    const state = await registry(this.#home);
    if (!state) throw new DeepSeekHarnessUnavailable();
    return state;
  }

  #owner(h: Header, state?: Registry) {
    if (!state) return this.#projects.find(p => within(p.root, h.cwd));
    const group = registeredGroup(state, h);
    return group && this.#projects.some(p => p.id === group.id) ? group : undefined;
  }

  async #load(c: Candidate, expectedProject: string, state: Registry | undefined, source?: Awaited<ReturnType<typeof header>>) {
    source ??= await header(c, !!state);
    if (!source) return;
    const p = this.#owner(source.head, state);
    if (!p || p.id !== expectedProject) return;
    const cached = this.#hot.get(c.file);
    if (cached?.stamp === source.stamp) return { data: cached.data, project: p, stamp: source.stamp };
    const bytes = await read(c.file, logLimit);
    if (!bytes || bytes.stamp !== source.stamp) return;
    const data = await projectLog(bytes.data, c, source.head);
    if (await fingerprint(c.file) !== bytes.stamp ||
        !(state ? await historicalPath(source.head.cwd) : await directory(source.head.cwd))) return;
    this.#hot.delete(c.file); this.#hot.set(c.file, { stamp: bytes.stamp, data });
    if (this.#hot.size > 6) this.#hot.delete(this.#hot.keys().next().value!);
    return { data, project: p, stamp: bytes.stamp };
  }

  async #scan() {
    const state = await this.#state();
    const next = new Map<string, Index>();
    const ambiguous = new Set<string>();
    for await (const c of candidates(this.#home)) {
      const source = await header(c, !!state);
      if (!source) continue;
      const p = this.#owner(source.head, state);
      if (!p) continue;
      const key = p.id+'/'+c.id, prior = this.#index.get(key);
      if (next.has(key)) { next.delete(key); ambiguous.add(key); }
      if (ambiguous.has(key)) continue;
      if (prior?.file === c.file && prior.stamp === source.stamp && this.#registryStamp === state?.stamp) {
        next.set(key, prior); continue;
      }
      const hit = await this.#load(c, p.id, state, source).catch(() => undefined);
      if (hit) next.set(key, { ...c, project: p, stamp: hit.stamp, summary: summary(source.head, p, hit.data, !!state) });
    }
    if (state && await fingerprint(path.join(this.#home, 'storages', 'workspace.json')) !== state.stamp) {
      throw new DeepSeekHarnessUnavailable();
    }
    this.#registryStamp = state?.stamp;
    this.#index = next;
    for (const key of this.#versions.keys()) if (!next.has(key)) this.#versions.delete(key);
    this.status = 'ready';
  }

  refresh() {
    return this.#refresh ??= this.#scan().catch(() => {
      this.#index.clear(); this.#hot.clear(); this.#versions.clear(); this.status = 'unavailable';
    }).finally(() => { this.#refresh = undefined; });
  }

  list() {
    return [...this.#index.values()].map(item => item.summary)
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
  }

  async #get(project: string, id: string) {
    if (this.status !== 'ready') throw new DeepSeekHarnessUnavailable();
    const entry = this.#index.get(project+'/'+id);
    if (!entry || entry.id !== id || entry.project.id !== project) return;
    const c = await latest(path.dirname(entry.file)).catch(() => undefined);
    const state = await this.#state();
    const data = c && (await this.#load(c, project, state).catch(() => undefined))?.data;
    if (state && await fingerprint(path.join(this.#home, 'storages', 'workspace.json')) !== state.stamp) return;
    return data;
  }

  async detail(project: string, id: string, options: { after?: string; before?: string; around?: string } = {}) {
    const data = await this.#get(project, id);
    if (!data) return;
    const unavailable = new Set<string>();
    for (const [ref, hash] of data.images) {
      if (!await fingerprint(this.#imageFile(hash))) unavailable.add(ref);
    }
    const visible = !unavailable.size ? data.turns : data.turns.map(t => ({ ...t,
      messages: t.messages.map(m => m.content ? { ...m, content: m.content.map(p =>
        p.type === 'image' && unavailable.has(p.id) ? { ...p, available: false } : p) } : m) }));
    const key = project+'/'+id, old = this.#versions.get(key);
    const reset = !old || old.turns.some((t, n) => visible[n]?.id !== t.id);
    const epoch = reset ? randomUUID() : old.epoch;
    let revision = reset ? 0 : old.revision;
    const versions = visible.map((t, n) => {
      const hash = digest(JSON.stringify(t)), prior = !reset && old.turns[n];
      return prior && prior.hash === hash ? prior : { id: t.id, hash, revision: ++revision };
    });
    this.#versions.set(key, { epoch, revision, turns: versions });
    const turns: VersionedTurn[] = visible.map((t, n) => ({ ...t, revision: versions[n].revision }));
    return turnUpdate({ epoch, revision, turns }, options.after, options.before, options.around);
  }

  async directory(project: string, id: string, before?: number) {
    const data = await this.#get(project, id);
    return data && turnDirectory(data.turns, before);
  }

  async activity(project: string, id: string) {
    const data = await this.#get(project, id);
    return data && turnActivity(data.turns);
  }

  #imageFile(hash: string) {
    return path.join(this.#home, 'attachments', 'v1', 'objects', hash.slice(0, 2), hash);
  }

  async attachment(project: string, id: string, attachment: string, original: boolean) {
    const hash = (await this.#get(project, id))?.images.get(attachment);
    if (!hash) return;
    const bytes = await read(this.#imageFile(hash), imageLimit);
    if (!bytes || createHash('sha256').update(bytes.data).digest('hex') !== hash) return;
    const result = await renderImageBuffer(bytes.data, original);
    if ((await this.#get(project, id))?.images.get(attachment) === hash) return result;
  }
}
