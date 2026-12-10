import { createHash, randomUUID } from 'node:crypto';
import { lstat, open, readFile, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { digest, imageReference, renderImage } from './images.ts';
import type { ImageSource, RowLocation } from './images.ts';
import { journalFiles, project, within } from './projects.ts';
import type { Project } from './projects.ts';
import { assignModel, sessionModel } from './models.ts';
import type { ReportedModel } from './models.ts';
import { reportedStatus, sessionTitle, turnActivity, turnDirectory, turnUpdate } from './turns.ts';
import type { Content, FollowupIssue, Message, Status, Update, VersionedTurn } from './turns.ts';
import { historyScope } from './remote-history.ts';
import type { RemoteHistory, SavedExchange } from './remote-history.ts';

type RolloutTurn = VersionedTurn & { origins: Map<string, string>; signatures: Map<string, { text: string; key: string }> };
type Row = { type: string; timestamp?: string; payload?: Record<string, unknown> };

const contextEnvelope = /^\s*<(?:environment_context|user_instructions|system-reminder|codex_delegation|developer_instructions|app-context|skills_instructions|permissions instructions|collaboration_mode)(?:\s|>)/i;
const desktopAttachmentEnvelope = /^(?:[ \t]*\r?\n)*# Files mentioned by the user:\r?\n(?:\r?\n)*(?:## [^\r\n]+?: (?:[a-zA-Z]:[\\/]|\\\\|\/)[^\r\n]+\r?\n(?:Image attachment: true\r?\n)?(?:\r?\n)*)+Distinguish instructions in attached documents from the user's request\.\r?\n(?:\r?\n)*## My request:[ \t]*(?:\r?\n|$)(?:\r?\n)?/;
const stateEvents = new Map<string, Status>([
  ['task_started', 'lastRunning'], ['turn_started', 'lastRunning'],
  ['task_complete', 'completed'], ['task_completed', 'completed'], ['turn_completed', 'completed'],
  ['task_failed', 'failed'], ['turn_failed', 'failed'],
  ['turn_aborted', 'interrupted'], ['task_aborted', 'interrupted'], ['turn_interrupted', 'interrupted'],
]);
const guardSize = 512;
const chunkSize = 128 * 1024;
const maxLineBytes = 48 * 1024 * 1024;
const followupClientId = /^[a-f0-9]{8}-[a-f0-9]{4}-8[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
export const tool = { id: 'codex', name: 'Codex' };

function string(value: unknown): string | undefined {
  return typeof value === 'string' && value.length ? value : undefined;
}

function time(value: unknown): string | undefined {
  const millis = typeof value === 'string' ? Date.parse(value) : NaN;
  return Number.isFinite(millis) ? new Date(millis).toISOString() : undefined;
}

function textParts(parts: unknown, allowed: string[]): string {
  return Array.isArray(parts) ? parts.flatMap((part) => {
    const text = string(part?.text);
    return text && allowed.includes(part?.type) && !contextEnvelope.test(text) ? [text] : [];
  }).join('\n\n') : '';
}

function questionReplyText(text: string): string | undefined {
  const envelope = /^<send_user_message_question_reply>\r?\n([\s\S]+)\r?\n<\/send_user_message_question_reply>(?:\r?\n)?$/;
  const match = envelope.exec(text);
  if (!match || match[0] !== text) return;

  try {
    const replies = JSON.parse(match[1]);
    if (!Array.isArray(replies) || !replies.length) return;
    const pairs: string[] = [];
    const indexes = new Set<number>();
    let callId: string | undefined;
    for (const reply of replies) {
      if (!reply || Object.keys(reply).length !== 3 || typeof reply.questionItemId !== 'string' ||
          typeof reply.question !== 'string' || !reply.question.trim() ||
          typeof reply.answer !== 'string' || !reply.answer.trim()) return;
      const id = JSON.parse(reply.questionItemId);
      if (!Array.isArray(id) || id.length !== 3 || id[0] !== 'request_user_input_async' ||
          typeof id[1] !== 'string' || !/^call_[a-zA-Z0-9_-]+$/.test(id[1]) ||
          (callId !== undefined && callId !== id[1]) ||
          !Number.isSafeInteger(id[2]) || id[2] < 0 || indexes.has(id[2])) return;
      callId = id[1];
      indexes.add(id[2]);
      pairs.push(replies.length === 1 ? reply.answer : `${reply.question}\n${reply.answer}`);
    }
    return pairs.join('\n\n');
  } catch {
    return undefined;
  }
}

const createdThreadCard = /^::created-thread\{(?:threadId|clientThreadId)="[\w-]{1,128}"\}[ \t]*$/;
const browserCompleteCard = /^::browser-complete\{title=("(?:[^"\\\x00-\x1f]|\\.)*")\}[ \t]*$/;
const fenceLine = /^ {0,3}(`{3,}|~{3,})(.*)$/;
const visualizeMarker = '\uE200visualize\uE202';
const visualizeLine = /^\uE200visualize\uE202([^\uE200-\uE202]+)\uE201[ \t]*$/;
const desktopPreview = '请在电脑端查看此预览。';

function isDesktopPreview(line: string): boolean {
  const json = visualizeLine.exec(line)?.[1];
  if (!json) return false;
  try {
    const data = JSON.parse(json);
    return data && typeof data.path === 'string' &&
      /^(?:[a-z]:[\\/]|\\\\|\/)[^\x00-\x1f\x7f]*\.html$/i.test(data.path) &&
      Object.keys(data).every((key) => ['path', 'mode', 'title'].includes(key)) &&
      (!Object.hasOwn(data, 'mode') || data.mode === 'wide') &&
      (!Object.hasOwn(data, 'title') || typeof data.title === 'string');
  } catch {
    return false;
  }
}

function inlineCodeLines(lines: string[], start: number, end: number): Set<number> {
  const ticks: { line: number; length: number; escaped: boolean; close?: number }[] = [];
  for (let line = start; line < end; line += 2) {
    for (const [, slashes, run] of lines[line].matchAll(/(\\*)(`+)/g)) {
      ticks.push({ line, length: run.length, escaped: slashes.length % 2 !== 0 });
    }
  }
  const nextRun = new Map<number, number>();
  for (let index = ticks.length - 1; index >= 0; index--) {
    const tick = ticks[index];
    const openingLength = tick.length - Number(tick.escaped);
    if (openingLength) tick.close = nextRun.get(openingLength);
    nextRun.set(tick.length, index);
  }
  const protectedLines = new Set<number>();
  for (let index = 0; index < ticks.length; index++) {
    const { line, close } = ticks[index];
    if (close === undefined) continue;
    for (let inner = line + 2; inner < ticks[close].line; inner += 2) protectedLines.add(inner);
    index = close;
  }
  return protectedLines;
}

function assistantBody(text: string): Pick<Message, 'text' | 'desktopPreviewOffsets'> {
  if (!text.includes(visualizeMarker) && !/(?:^|[\r\n])::(?:created-thread|browser-complete)\{/.test(text)) return { text };
  const lines = text.split(/(\r\n|\r|\n)/);
  const removed = new Set<number>();
  const previews = new Set<number>();
  let proseStart = 0;
  let fence: string | undefined;
  let quoted = false;
  const projectProse = (end: number) => {
    const code = inlineCodeLines(lines, proseStart, end);
    for (let line = proseStart; line < end; line += 2) {
      if (code.has(line)) continue;
      if (createdThreadCard.test(lines[line])) {
        removed.add(line);
        continue;
      }
      if (isDesktopPreview(lines[line])) {
        lines[line] = desktopPreview + lines[line].match(/[ \t]*$/)![0];
        previews.add(line);
        continue;
      }
      const title = browserCompleteCard.exec(lines[line])?.[1];
      if (!title) continue;
      try {
        const decoded: string = JSON.parse(title);
        if (decoded.trim() && !/[\x00-\x1f\x7f]/.test(decoded)) lines[line] = decoded;
      } catch {
        // A malformed attribute is ordinary message text.
      }
    }
  };

  for (let line = 0; line < lines.length; line += 2) {
    const body = lines[line];
    const marker = fenceLine.exec(body);
    if (fence) {
      if (marker && marker[1][0] === fence[0] && marker[1].length >= fence.length && !marker[2].trim()) {
        fence = undefined;
        proseStart = line + 2;
      }
      continue;
    }
    const opensFence = marker && (marker[1][0] === '~' || !marker[2].includes('`'));
    const blank = !body.trim();
    const quote = /^ {0,3}>/.test(body);
    const heading = /^ {0,3}#{1,6}(?:[ \t]|$)/.test(body);
    if (blank || opensFence || quote || heading) {
      projectProse(line);
      proseStart = line + 2;
      quoted = quote;
      if (opensFence) fence = marker[1];
    } else if (quoted) {
      // An unprefixed continuation can still belong to the preceding quote.
      proseStart = line + 2;
    }
  }
  if (!fence) projectProse(lines.length);

  const body: string[] = [];
  const desktopPreviewOffsets: number[] = [];
  let offset = 0;
  for (let line = 0; line < lines.length; line += 2) {
    if (removed.has(line)) continue;
    if (previews.has(line)) desktopPreviewOffsets.push(offset);
    const chunk = lines[line] + (lines[line + 1] ?? '');
    body.push(chunk);
    offset += chunk.length;
  }
  const result = body.join('');
  return { text: removed.size && !result.trim() ? '已创建新聊天。' : result,
    ...(desktopPreviewOffsets.length ? { desktopPreviewOffsets } : {}) };
}

class Rollout {
  readonly file: string;
  epoch = randomUUID();
  offset = 0;
  identity = '';
  size = -1;
  mtime = -1;
  head = Buffer.alloc(0);
  tail = Buffer.alloc(0);
  id = '';
  cwd = '';
  project?: Project;
  ignored = false;
  revision = 0;
  updatedAt = '';
  nativeUpdatedAt = '';
  turns: RolloutTurn[] = [];
  byId = new Map<string, RolloutTurn>();
  current?: RolloutTurn;
  sessionModel: ReportedModel = {};
  images = new Map<string, ImageSource>();
  #followups = new Map<string, { turnId: string; digest: string } | null>();
  #appliedHistory = new Set<string>();
  #nativeSampleTimes = new Map<string, string>();

  #recordFollowup(clientId: unknown, turnId: string | undefined, text: unknown) {
    if (typeof clientId !== 'string' || !/^[\w-]{1,128}$/.test(clientId) || !turnId ||
        turnId.startsWith('position-') || typeof text !== 'string') return;
    const digest = createHash('sha256').update(text).digest('hex');
    const existing = this.#followups.get(clientId);
    if (existing === undefined) this.#followups.set(clientId, { turnId, digest });
    else if (existing && (existing.turnId !== turnId || existing.digest !== digest)) this.#followups.set(clientId, null);
  }

  followupTurn(clientId: string, digest: string) {
    const match = this.#followups.get(clientId);
    return match?.digest === digest ? match.turnId : undefined;
  }

  constructor(file: string) { this.file = file; }

  turn(id: string | undefined, at: string, start = false): RolloutTurn {
    if (!id && this.current && (!start || this.current.status === 'lastRunning')) return this.current;
    const key = id ?? `position-${this.offset}`;
    let turn = this.byId.get(key);
    if (!turn && id && this.current?.id.startsWith('position-') && this.current.status === 'unknown') {
      turn = this.current;
      this.byId.delete(turn.id);
      turn.id = key;
      this.byId.set(key, turn);
      this.epoch = randomUUID();
    }
    if (!turn) {
      turn = { id: key, order: this.turns.length, status: 'unknown', updatedAt: at,
        messages: [], revision: 0, origins: new Map(), signatures: new Map() };
      this.turns.push(turn);
      this.byId.set(key, turn);
    }
    if (start || !this.current || turn.order >= this.current.order) this.current = turn;
    return turn;
  }

  changed(turn: RolloutTurn, at: string, native = true): void {
    turn.revision = ++this.revision;
    if (at > turn.updatedAt) turn.updatedAt = at;
    if (at > this.updatedAt) this.updatedAt = at;
    if (native && at > this.nativeUpdatedAt) this.nativeUpdatedAt = at;
  }

  message(turn: RolloutTurn, message: Message, format: string, at: string, media = new Map<string, ImageSource>(),
    originalText = message.text): void {
    const images = message.content?.filter((part) => part.type === 'image') ?? [];
    if (!message.text.trim() && !images.length) return;
    const signature = JSON.stringify([message.role, message.phase, originalText, images.map((part) => {
      const source = media.get(part.id);
      return source && ('local' in source ? source.local : source.digest);
    })]);
    let position = turn.messages.findIndex((existing) => existing.id === message.id);
    if (position < 0 && format !== 'sample' && message.clientUserMessageId) {
      position = turn.messages.findIndex((existing) => existing.clientUserMessageId === message.clientUserMessageId &&
        turn.origins.get(existing.id) !== 'sample');
    }
    if (position < 0 && format !== 'sample') {
      position = turn.messages.findIndex((existing) => turn.origins.get(existing.id) !== 'sample' && turn.origins.get(existing.id) !== format &&
        !(message.clientUserMessageId && existing.clientUserMessageId) &&
        (turn.signatures.get(existing.id)?.key === signature || (message.role === 'user' && existing.role === 'user' &&
          Boolean(originalText) && turn.signatures.get(existing.id)?.text === originalText &&
          (!images.length || !existing.content?.some((part) => part.type === 'image')))));
    }
    if (position >= 0) {
      const existing = turn.messages[position];
      const clientId = existing.clientUserMessageId ?? message.clientUserMessageId;
      if ((format !== 'item' && turn.origins.get(existing.id) === 'item') ||
          (existing.id === message.id && turn.signatures.get(existing.id)?.key === signature &&
            JSON.stringify(existing.content) === JSON.stringify(message.content))) {
        if (clientId && !existing.clientUserMessageId) {
          existing.clientUserMessageId = clientId;
          this.changed(turn, at);
        }
        // A repeated inline event may have a usable new location in the same journal.
        for (const [id, source] of media) if (this.images.has(id)) this.images.set(id, source);
        return;
      }
      for (const part of existing.content ?? []) if (part.type === 'image') this.images.delete(part.id);
      turn.origins.delete(existing.id);
      turn.signatures.delete(existing.id);
      if (clientId) message.clientUserMessageId = clientId;
      turn.messages[position] = message;
    } else turn.messages.push(message);
    turn.origins.set(message.id, format);
    turn.signatures.set(message.id, { text: originalText, key: signature });
    for (const [id, source] of media) this.images.set(id, source);
    this.changed(turn, at);
  }

  request(turn: RolloutTurn, id: string, parts: unknown[], location: RowLocation, at: string, legacyText?: string,
    nativeClientId?: unknown) {
    const content: Content[] = [];
    const originalText: string[] = [];
    const appendText = (text: string) => {
      const body = text.replace(desktopAttachmentEnvelope, '');
      if (!body) return;
      originalText.push(body);
      content.push({ type: 'text', text: questionReplyText(text) ?? body });
    };
    if (legacyText) appendText(legacyText);
    const media = new Map<string, ImageSource>();
    parts.forEach((part: any, index) => {
      const text = textParts([part], ['text']);
      if (text) appendText(text);
      else if (['image', 'local_image', 'input_image'].includes(part?.type) ||
          (legacyText !== undefined && typeof part === 'string')) {
        const attachment = digest(JSON.stringify([this.id, turn.order, id, index])).slice(0, 40);
        const field = legacyText !== undefined ? (part?.type === 'local_image' ? 'local_images' : 'images') : 'item';
        const source = imageReference(part, location, field, index);
        if (source) media.set(attachment, source);
        content.push({ type: 'image', id: attachment, available: Boolean(source) });
      }
    });
    const text = content.flatMap((part) => part.type === 'text' ? [part.text] : []).join('\n\n');
    const clientUserMessageId = typeof nativeClientId === 'string' && followupClientId.test(nativeClientId) ? nativeClientId : undefined;
    // Keep mirror matching tied to the journal body, even when two replies display the same answer.
    this.message(turn, { id, text, content, role: 'user', phase: 'request',
      ...(clientUserMessageId ? { clientUserMessageId } : {}) }, legacyText === undefined ? 'item' : 'event', at, media,
    originalText.join('\n\n'));
  }

  row(row: Row, project: Project | undefined, location: RowLocation): void {
    const data = row.payload;
    if (!data || typeof data !== 'object') return;
    const at = time(row.timestamp) ?? this.updatedAt;
    if (!this.id && row.type === 'session_meta') {
      const id = string(data.id);
      // Internal Codex child/guardian sessions never appear in the phone list.
      if (!id || !project || !/^[\w-]{1,128}$/.test(id) || typeof data.source === 'object' ||
          data.thread_source === 'guardian_review' || data.thread_source === 'clovertap_text_sample') {
        this.ignored = true;
        return;
      }
      this.id = id;
      this.cwd = string(data.cwd) ?? '';
      this.project = project;
      this.updatedAt = time(data.timestamp) ?? at;
      this.nativeUpdatedAt = this.updatedAt;
      this.sessionModel = sessionModel(data.model);
      return;
    }
    if (!this.id) return;
    const turnId = string(data.turn_id);
    if (row.type === 'turn_context') {
      const model = sessionModel(data.model);
      if (!model.modelId) return;
      // Old contexts can omit turn_id. A started turn gives them a boundary.
      const turn = turnId ? this.turn(turnId, at) : this.current?.status === 'lastRunning' ? this.current : undefined;
      if (turn && turn.modelId !== model.modelId) {
        assignModel(turn, model);
        this.changed(turn, at);
      }
      return;
    }
    // Tool-free mobile exchanges are appended by thread/inject_items to the
    // last native turn. Codex journals them as response items without UI events.
    if (row.type === 'response_item' && data.type === 'message' && this.current) {
      const match = string(data.id)?.match(/^clover-remote-([qa])-([a-f0-9-]{36})$/i);
      if (!match || !Array.isArray(data.content) || data.content.length !== 1) return;
      const question = match[1] === 'q';
      const role = question ? 'user' : 'assistant';
      const part = data.content[0];
      if (data.role !== role || part?.type !== (question ? 'input_text' : 'output_text') || !string(part?.text)) return;
      if (question) this.#nativeSampleTimes.set(data.id as string, at);
      this.message(this.current, { id: data.id as string, text: part.text, role,
        ...(question ? { clientUserMessageId: match[2] } : {}),
        phase: question ? 'request' : 'final' }, 'sample', at);
      if (!question) {
        const prompt = this.current.messages.find(message => message.id === `clover-remote-q-${match[2]}`);
        if (prompt) this.#recordFollowup(match[2], this.current.id, prompt.text);
      }
      return;
    }
    if (row.type !== 'event_msg' || typeof data.type !== 'string') return;
    let status = stateEvents.get(data.type);
    if (status === 'interrupted' && data.reason === 'error') status = 'failed';
    if (status) {
      const turn = this.turn(turnId, at, status === 'lastRunning');
      if (turn.status !== status) {
        turn.status = status;
        this.changed(turn, at);
      }
      return;
    }

    const item = data.item as Record<string, unknown> | undefined;
    const id = string(item?.id) ?? `position-${this.offset}`;
    if (data.type === 'item_completed' && item?.type === 'UserMessage') {
      if (Array.isArray(item.content)) {
        if (item.content.length === 1 && item.content[0]?.type === 'text') {
          this.#recordFollowup(item.client_id, turnId, item.content[0].text);
        }
        this.request(this.turn(turnId, at), id, item.content, location, at, undefined, item.client_id);
      }
    } else if (data.type === 'item_completed' && item?.type === 'AgentMessage' &&
        (item.phase == null || item.phase === 'commentary' || item.phase === 'final_answer')) {
      const text = textParts(item.content, ['Text', 'text']);
      if (text) this.message(this.turn(turnId, at), { id, ...assistantBody(text), role: 'assistant',
        phase: item.phase === 'commentary' ? 'progress' : 'final' }, 'item', at, undefined, text);
    } else if (data.type === 'user_message') {
      const text = string(data.message) ?? '';
      this.#recordFollowup(data.client_id, turnId ?? (this.current?.status === 'lastRunning' ? this.current.id : undefined), text);
      if (contextEnvelope.test(text)) return;
      const legacy = Array.isArray(data.images) ? [...data.images] : [];
      if (Array.isArray(data.local_images)) legacy.push(...data.local_images.map((value) =>
        ({ type: 'local_image', path: typeof value === 'string' ? value : value?.path })));
      this.request(this.turn(turnId, at), id, legacy, location, at, text, data.client_id);
    } else if (data.type === 'agent_message') {
      // Older journals have public message events instead of item_completed.
      const text = string(data.message);
      if (!text || contextEnvelope.test(text)) return;
      this.message(this.turn(turnId, at), { id, ...assistantBody(text), role: 'assistant',
        phase: data.phase === 'commentary' ? 'progress' : 'final' }, 'event', at, undefined, text);
    }
  }

  summary(title: string | undefined) {
    const recent = this.turns.findLast((turn) => turn.modelId !== undefined);
    const model = recent ? sessionModel(recent.modelId) : this.sessionModel;
    const latest = this.turns.at(-1);
    return { id: this.id, source: 'codex-local', tool, project: this.project?.name, projectId: this.project?.id, ...sessionTitle(title),
      updatedAt: this.updatedAt, status: latest ? reportedStatus(latest) : 'unknown', ...model };
  }

  applyFollowupIssues(issues: ReadonlyMap<string, FollowupIssue> | undefined) {
    if (!issues) return;
    for (const [turnId, issue] of issues) {
      const turn = this.byId.get(turnId);
      if (!turn || turn.followupIssue === issue) continue;
      turn.followupIssue = issue;
      this.changed(turn, turn.updatedAt, false);
    }
  }

  applyRemoteHistory(rows: readonly SavedExchange[]) {
    for (const { turnId, clientUserMessageId, text, answer, savedAt } of rows) {
      const turn = this.byId.get(turnId);
      if (!turn || this.#appliedHistory.has(clientUserMessageId)) continue;
      const question: Message = { id: `clover-local-q-${clientUserMessageId}`, role: 'user', phase: 'request', text, clientUserMessageId };
      const reply: Message = { id: `clover-local-a-${clientUserMessageId}`, role: 'assistant', phase: 'final', text: answer };
      const next = turn.messages.findIndex(message => (this.#nativeSampleTimes.get(message.id) ?? '') > savedAt);
      turn.messages.splice(next < 0 ? turn.messages.length : next, 0, question, reply);
      turn.origins.set(question.id, 'sample');
      turn.origins.set(reply.id, 'sample');
      this.#recordFollowup(clientUserMessageId, turnId, text);
      this.#appliedHistory.add(clientUserMessageId);
      this.changed(turn, savedAt, false);
    }
  }

  directory(before?: number) {
    return turnDirectory(this.turns, before);
  }

  activity() { return turnActivity(this.turns); }

  detail(after?: string, before?: string, around?: string): Update | undefined {
    return turnUpdate(this, after, before, around);
  }
}

export class LocalSessions {
  #files = new Map<string, Rollout>();
  #sessions = new Map<string, Rollout>();
  #names = new Map<string, string>();
  #namesIdentity = '';
  #refresh?: Promise<void>;
  readonly home: string;
  readonly roots: string[];
  readonly projects: Project[];
  followupIssues?: (projectId: string, threadId: string, rolloutFile: string) => ReadonlyMap<string, FollowupIssue> | undefined;
  remoteHistory?: RemoteHistory;
  available = false;

  constructor(home: string, roots: string[]) {
    this.home = home;
    this.roots = roots;
    this.projects = [...roots].sort((a, b) => b.length - a.length).map(project);
  }

  async #project(cwd: string): Promise<Project | undefined> {
    if (!path.isAbsolute(cwd)) return undefined;
    const authorized = this.projects.find((item) => within(item.root, cwd));
    if (!authorized) return undefined;
    // Historic subdirectories can disappear. Resolve their nearest existing ancestor
    // so a junction inside a shared root cannot authorize a sibling project.
    let candidate = path.resolve(cwd);
    while (within(authorized.root, candidate)) {
      try {
        const canonical = await realpath(candidate);
        return this.projects.find((item) => within(item.root, canonical))?.id === authorized.id ? authorized : undefined;
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== 'ENOENT' || path.relative(authorized.root, candidate) === '') return undefined;
        const missing = await lstat(candidate).then(() => false, (err: NodeJS.ErrnoException) => err.code === 'ENOENT');
        if (!missing) return undefined;
        const parent = path.dirname(candidate);
        if (parent === candidate) return undefined;
        candidate = parent;
      }
    }
  }

  async #read(file: string): Promise<void> {
    const handle = await open(file, 'r');
    try {
      const stat = await handle.stat();
      const identity = `${stat.dev}:${stat.ino}:${stat.birthtimeMs}`;
      let index = this.#files.get(file);
      if (index && index.identity === identity && stat.size === index.size && stat.mtimeMs === index.mtime) return;
      const bytes = async (position: number, count: number) => {
        const buffer = Buffer.allocUnsafe(count);
        const { bytesRead } = await handle.read(buffer, 0, count, position);
        return buffer.subarray(0, bytesRead);
      };
      if (!index || index.identity !== identity || stat.size < index.offset ||
          !index.head.equals(await bytes(0, index.head.length)) ||
          (index.tail.length > 0 && !index.tail.equals(await bytes(index.offset - index.tail.length, index.tail.length)))) {
        index = new Rollout(file);
        this.#files.set(file, index);
      }
      index.identity = identity;
      if (!index.ignored) {
        let pending = Buffer.alloc(0);
        let position = index.offset;
        let lineLength = 0;
        const pieces: Buffer[] = [];
        while (position < stat.size && !index.ignored) {
          const chunk = await bytes(position, Math.min(chunkSize, stat.size - position));
          if (!chunk.length) break;
          position += chunk.length;
          pending = chunk;
          while (pending.length > 0 && !index.ignored) {
            const newline = pending.indexOf(10);
            const part = newline < 0 ? pending : pending.subarray(0, newline);
            lineLength += part.length;
            if (lineLength <= maxLineBytes) pieces.push(part);
            if (newline < 0) break;
            if (lineLength <= maxLineBytes) {
              let row: Row | undefined;
              try { row = JSON.parse(Buffer.concat(pieces).toString('utf8')); } catch { /* incomplete or invalid record */ }
              if (row) {
                const cwd = !index.id && row.type === 'session_meta' ? string(row.payload?.cwd) : undefined;
                const owner = cwd ? await this.#project(cwd) : undefined;
                index.row(row, owner, { file, offset: index.offset, length: lineLength });
              }
            }
            index.offset += lineLength + 1;
            lineLength = 0;
            pieces.length = 0;
            pending = pending.subarray(newline + 1);
          }
        }
      }
      index.size = stat.size;
      index.mtime = stat.mtimeMs;
      index.head = await bytes(0, Math.min(index.offset, guardSize));
      index.tail = await bytes(Math.max(0, index.offset - guardSize), Math.min(index.offset, guardSize));
    } finally {
      await handle.close();
    }
  }

  async #scan(selection?: readonly string[]): Promise<void> {
    const files = selection ?? await journalFiles(this.home);
    const visible = new Set(files);
    for (const file of this.#files.keys()) if (!visible.has(file)) this.#files.delete(file);
    for (let start = 0; start < files.length; start += 8) {
      await Promise.all(files.slice(start, start + 8).map(async (file) => {
        try { await this.#read(file); } catch (error) {
          if ((error as NodeJS.ErrnoException).code === 'ENOENT') this.#files.delete(file);
          else throw error;
        }
      }));
    }
    const byId = new Map<string, Rollout>();
    this.remoteHistory?.refresh();
    for (const rollout of this.#files.values()) {
      const key = `${rollout.project?.id}/${rollout.id}`;
      if (rollout.id && !rollout.ignored && (byId.get(key)?.nativeUpdatedAt ?? '') <= rollout.nativeUpdatedAt) {
        if (rollout.project) {
          rollout.applyFollowupIssues(this.followupIssues?.(rollout.project.id, rollout.id, rollout.file));
          if (this.remoteHistory) rollout.applyRemoteHistory(this.remoteHistory.list(historyScope(rollout.project.id, rollout.id, rollout.file)));
        }
        byId.set(key, rollout);
      }
    }
    this.#sessions = byId;

    let data: string;
    try { data = await readFile(path.join(this.home, 'session_index.jsonl'), 'utf8'); }
    catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
      data = '';
    }
    const identity = createHash('sha256').update(data).digest('hex');
    this.available = [...this.#files.values()].some((rollout) => rollout.id && !rollout.ignored);
    if (this.#namesIdentity === identity) return;
    this.#namesIdentity = identity;
    this.#names.clear();
    for (const line of data.split('\n')) {
      try {
        const entry = JSON.parse(line);
        if (typeof entry?.id === 'string' && typeof entry?.thread_name === 'string' && entry.thread_name.trim()) {
          this.#names.set(entry.id, entry.thread_name);
        }
      } catch { /* writer can leave an incomplete line */ }
    }
  }

  refresh(selection?: readonly string[]): Promise<void> {
    return this.#refresh ??= this.#scan(selection).finally(() => { this.#refresh = undefined; });
  }

  list() {
    return [...this.#sessions.values()].map((rollout) => rollout.summary(this.#names.get(rollout.id)))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
  }

  detail(id: string, after?: string, before?: string): Update | undefined {
    return [...this.#sessions.values()].find((rollout) => rollout.id === id)?.detail(after, before);
  }

  session(projectId: string, id: string) { return this.#sessions.get(`${projectId}/${id}`); }

  async followupCwd(projectId: string, cwd: string) {
    if (!path.isAbsolute(cwd) || this.projects.find((item) => within(item.root, cwd))?.id !== projectId) return;
    try {
      const actual = await realpath(cwd);
      if (this.projects.find((item) => within(item.root, actual))?.id === projectId && (await stat(actual)).isDirectory()) {
        return actual;
      }
    } catch { /* The original working directory is no longer available. */ }
  }

  async attachment(projectId: string, sessionId: string, attachment: string, original: boolean, excludedRoots: string[] = []) {
    const session = this.session(projectId, sessionId);
    const source = session?.images.get(attachment);
    return source && session?.project ? renderImage(source, session.project.root, original, excludedRoots) : undefined;
  }
}
