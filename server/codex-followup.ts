import { execFile, spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { realpath, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as pause } from 'node:timers/promises';
import { promisify } from 'node:util';
import type { InteractionRequest } from './codex-interactions.ts';
import { journalHeader, within } from './projects.ts';

type ObjectValue = Record<string, unknown>;
export type CodexFollowupIssue = 'interaction_required' | 'background_interaction_required' | 'execution_failed' | 'outcome_unknown';
type FollowupCode = 'unauthorized' | 'session_not_found' | 'session_mismatch' | 'session_busy' |
  'desktop_resume_required' | 'remote_protocol_unavailable' | 'remote_provider_unavailable' |
  'remote_text_only' | 'codex_unavailable' | 'interaction_required' | 'outcome_unknown' | 'interaction_desktop_owned';
export type RemoteExchange = { turnId: string; clientUserMessageId: string; text: string; answer: string };
export type CodexFollowupInput = {
  threadId: string;
  cwd: string;
  text: string;
  home?: string;
  rolloutPath?: string;
  lastTurnId?: string;
  clientUserMessageId?: string;
  allowQueue?: boolean;
  nativeTask?: boolean;
  interaction?: {
    plan: boolean;
    automatic?: boolean;
    show: (turnId: string, request: InteractionRequest) => boolean;
    resolved: (turnId?: string, requestId?: string | number) => void;
  };
  queueBehindTurn?: boolean;
  remote?: boolean;
  remoteContext?: ReadonlyArray<{ text: string; answer: string }>;
  persistRemoteExchange?: (exchange: RemoteExchange) => void;
  canStart?: () => boolean;
  stillAuthorized?: () => boolean;
  onState?: (state: { turnId: string; code: CodexFollowupIssue }) => void;
};
export type CodexFollowupResult = { turnId: string } | { queuedSubmissionId: string };

const messages: Record<FollowupCode | CodexFollowupIssue, string> = {
  unauthorized: '这次追问的电脑端授权已失效。',
  session_not_found: '电脑端找不到这条 Codex 会话。',
  session_mismatch: '电脑端 Codex 会话或工作目录已变化，请刷新后重试。',
  session_busy: '该会话正在电脑端使用，请在空闲后重试。',
  desktop_resume_required: '请在电脑端继续或释放该会话，再发送追问。',
  remote_protocol_unavailable: '电脑端 Codex 暂未提供此会话所需的纯文字协议。',
  remote_provider_unavailable: 'Codex 模型或服务商暂时无法完成这次纯文字追问。',
  remote_text_only: 'Codex 没有给出纯文字回答。请换个问法，或在电脑上继续。',
  codex_unavailable: '电脑端 Codex 暂时无法安全续接这条会话。',
  interaction_desktop_owned: 'Codex 桌面仍持有此会话。请在原窗口处理，或等会话空闲并关闭原会话后再发起手机互动。',
  interaction_required: 'Codex 请求了电脑端确认或输入，手机端已拒绝此次请求。',
  background_interaction_required: '后台 Codex 请求了确认或输入，因没有可操作的客户端而关闭。请在电脑上的 Codex 原会话继续。',
  execution_failed: 'Codex 未能完成这次追问。',
  outcome_unknown: '电脑端连接中断，无法确认追问结果。请先查看会话。',
};

export class CodexFollowupError extends Error {
  readonly code: FollowupCode;
  readonly uncertain: boolean;
  constructor(code: FollowupCode, uncertain = code === 'outcome_unknown') {
    super(messages[code]);
    this.code = code;
    this.uncertain = uncertain;
  }
}

class RpcError extends Error {
  readonly code: unknown;
  constructor(message: string, code: unknown) {
    super(message);
    this.code = code;
  }
}

const idPattern = /^[\w-]{1,128}$/;
const terminal = new Set(['completed', 'interrupted', 'failed']);
const journalTerminal = new Set(['task_complete', 'task_completed', 'turn_completed', 'task_failed',
  'turn_failed', 'turn_aborted', 'task_aborted', 'turn_interrupted']);
const requestTimeout = 15_000;
const owned = new Set<string>();
const runFile = promisify(execFile);
let installedExecutable: string | undefined;

function record(value: unknown): ObjectValue | undefined {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as ObjectValue : undefined;
}

function field(value: unknown, name: string): string | undefined {
  const entry = record(value)?.[name];
  return typeof entry === 'string' ? entry : undefined;
}

function samePath(first: string, second: string) {
  return path.relative(first, second) === '';
}

async function canonical(value: unknown): Promise<string | undefined> {
  if (typeof value !== 'string' || !path.isAbsolute(value)) return undefined;
  return realpath(value).catch(() => undefined);
}

async function verifiedExecutable(file: unknown) {
  const resolved = await canonical(file);
  if (resolved && (await stat(resolved).catch(() => undefined))?.isFile()) return resolved;
}

async function codexExecutable(cwd: string) {
  const configured = process.env.CODEX_EXECUTABLE || process.env.CODEX_APP_RUNTIME_CLI_PATH;
  if (configured) return verifiedExecutable(configured);
  const cached = await verifiedExecutable(installedExecutable);
  if (cached && !within(cwd, cached)) return cached;
  const windows = process.env.SystemRoot;
  if (process.platform === 'win32' && windows && path.isAbsolute(windows)) {
    const powershell = path.join(windows, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
    const script = "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; " +
      '(Get-AppxPackage -Name OpenAI.Codex | Sort-Object Version -Descending | Select-Object -First 1).InstallLocation';
    const result = await runFile(powershell, ['-NoProfile', '-NonInteractive', '-Command', script],
      { cwd: windows, windowsHide: true, timeout: 5_000 }).catch(() => undefined);
    const install = result?.stdout.trim();
    if (install && path.isAbsolute(install)) {
      const storeExe = await verifiedExecutable(path.join(install, 'app', 'resources', 'codex.exe'));
      if (storeExe && !within(cwd, storeExe)) return installedExecutable = storeExe;
    }
  }
  for (const directory of (process.env.PATH ?? '').split(path.delimiter)) {
    if (!path.isAbsolute(directory) || within(cwd, directory)) continue;
    const candidate = await verifiedExecutable(path.join(directory, 'codex.exe'));
    if (candidate && !within(cwd, candidate)) return installedExecutable = candidate;
  }
}

const validId = (value: unknown): value is string => typeof value === 'string' && idPattern.test(value);

function isWindowsWriter(response: ObjectValue | undefined) {
  // The qualified Windows CLI uses a cross-process writer lock for local
  // persistent threads. Older releases may resume the same rollout concurrently.
  const version = field(response, 'userAgent')?.match(/^[^/]+\/(\d+)\.(\d+)\./);
  return response?.platformOs === 'windows' && version && Number(version[1]) === 0 && Number(version[2]) >= 173;
}

class AppServer {
  #child;
  #lines;
  #id = 0;
  #closed = false;
  #pending = new Map<number, { resolve: (result: unknown) => void; reject: (error: Error) => void }>();
  readonly closed: Promise<void>;
  onEvent: (message: ObjectValue) => void = () => {};

  constructor(executable: string, cwd: string, home: string, textOnly: boolean) {
    const args = ['app-server', '--listen', 'stdio://'];
    if (textOnly) args.push('--disable', 'hooks');
    this.#child = spawn(executable, args, {
      cwd, env: { ...process.env, CODEX_HOME: home }, stdio: ['pipe', 'pipe', 'ignore'], windowsHide: true,
    });
    this.#lines = createInterface({ input: this.#child.stdout });
    const disconnected = () => {
      this.#closed = true;
      for (const response of this.#pending.values()) response.reject(new Error('Codex connection closed'));
    };
    this.closed = new Promise<void>(resolve => this.#child.once('close', () => { disconnected(); resolve(); }));
    this.#child.on('error', disconnected);
    this.#child.stdin.on('error', disconnected);
    this.#child.stdout.on('error', disconnected);
    this.#lines.on('line', (line) => {
      let message: ObjectValue | undefined;
      try { message = record(JSON.parse(line)); } catch { return; }
      if (!message) return;
      if (typeof message.method === 'string') {
        this.onEvent(message);
        return;
      }
      if (typeof message.id !== 'number') return;
      const pending = this.#pending.get(message.id);
      if (message.error) pending?.reject(new RpcError(field(message.error, 'message') ?? 'Codex rejected the request',
        record(message.error)?.code));
      else pending?.resolve(message.result);
    });
  }

  send(message: ObjectValue) {
    if (this.#closed) throw new Error('Codex connection closed');
    this.#child.stdin.write(`${JSON.stringify(message)}\n`);
  }

  async call(method: string, params: ObjectValue, timeout = requestTimeout): Promise<unknown> {
    const id = ++this.#id;
    let timer: NodeJS.Timeout | undefined;
    try {
      return await new Promise<unknown>((resolve, reject) => {
        this.#pending.set(id, { resolve, reject });
        timer = setTimeout(() => reject(new Error('Codex response timed out')), timeout);
        this.send({ id, method, params });
      });
    } finally {
      clearTimeout(timer);
      this.#pending.delete(id);
    }
  }

  async close() {
    this.#child.stdin.end();
    const kill = setTimeout(() => this.#child.kill(), 5_000);
    try { await this.closed; }
    finally { clearTimeout(kill); this.#lines.close(); }
  }
}

async function verifyThread(value: unknown, id: string, cwd: string, sessions: string, expected?: string) {
  const thread = record(value);
  if (!thread) throw new CodexFollowupError('session_not_found');
  const [currentCwd, rollout] = await Promise.all([canonical(thread.cwd), canonical(thread.path)]);
  if (thread.id !== id || thread.ephemeral !== false || thread.parentThreadId || !currentCwd ||
      !samePath(cwd, currentCwd) || !rollout || !within(sessions, rollout) ||
      (expected && !samePath(expected, rollout))) throw new CodexFollowupError('session_mismatch');
  const header = await journalHeader(rollout);
  const journalCwd = await canonical(header?.root);
  if (header?.id !== id || !journalCwd || !samePath(cwd, journalCwd)) throw new CodexFollowupError('session_mismatch');
  return { status: field(thread.status, 'type'), rollout };
}

async function latestTurn(server: AppServer, threadId: string, expected?: string, remote = false, allowInProgress = false) {
  const result = record(await server.call('thread/turns/list', { threadId, limit: 1, sortDirection: 'desc', itemsView: 'notLoaded' }));
  if (remote && !Array.isArray(result?.data)) throw protocolUnavailable();
  const turn = Array.isArray(result?.data) ? record(result.data[0]) : undefined;
  const status = field(turn, 'status');
  if (!validId(turn?.id) || !status || (!terminal.has(status) && !(allowInProgress && status === 'inProgress')) ||
      (expected && turn.id !== expected)) {
    throw new CodexFollowupError('session_busy');
  }
  return { id: turn.id, status };
}

async function verifyNoPendingWork(server: AppServer, threadId: string, remote = false) {
  const queue = record(await server.call('thread/queue/list', { threadId, limit: 1 }));
  if (!Array.isArray(queue?.data)) throw remote ? protocolUnavailable() : unavailable();
  if (queue.data.length) throw new CodexFollowupError('session_busy');
  const goal = record(await server.call('thread/goal/get', { threadId }));
  if (!goal || !Object.hasOwn(goal, 'goal')) throw remote ? protocolUnavailable() : unavailable();
  if (field(goal.goal, 'status') === 'active') throw new CodexFollowupError('session_busy');
}

async function* journalEvents(rollout: string, offset: number) {
  const input = createReadStream(rollout, { start: offset });
  const lines = createInterface({ input });
  try {
    for await (const line of lines) {
      let row: ObjectValue | undefined;
      try { row = record(JSON.parse(line)); } catch { continue; }
      const event = record(row?.payload);
      if (row?.type === 'event_msg' && event) yield event;
    }
  } finally {
    lines.close();
    input.destroy();
  }
}

async function journalCompleted(rollout: string, offset: number, turnId: string) {
  for await (const event of journalEvents(rollout, offset)) {
    if (event.turn_id === turnId && journalTerminal.has(field(event, 'type') ?? '')) return true;
  }
  return false;
}

async function journalAdmission(rollout: string, offset: number, id: string, text: string) {
  for await (const event of journalEvents(rollout, offset)) {
    const item = record(event.item);
    if (!validId(event.turn_id) || event.type !== 'item_completed' || item?.type !== 'UserMessage' ||
        item.client_id !== id || !Array.isArray(item.content) || item.content.length !== 1) continue;
    const message = record(item.content[0]);
    if (message?.type === 'text' && message.text === text) return event.turn_id;
  }
}

function rejectInteraction(server: AppServer, message: ObjectValue) {
  const id = message.id;
  const method = message.method;
  if (typeof id !== 'string' && typeof id !== 'number') return false;
  const approval = method === 'item/commandExecution/requestApproval' || method === 'item/fileChange/requestApproval';
  if (approval) {
    const choices = record(message.params)?.availableDecisions;
    const decision = Array.isArray(choices) && !choices.includes('decline') && choices.includes('cancel') ? 'cancel' : 'decline';
    server.send({ id, result: { decision } });
  }
  else if (method === 'execCommandApproval' || method === 'applyPatchApproval') {
    server.send({ id, result: { decision: { denied: { rejection: 'This client cannot approve Codex requests.' } } } });
  }
  else if (method === 'item/permissions/requestApproval') server.send({ id, result: { permissions: {}, scope: 'turn' } });
  else if (method === 'mcpServer/elicitation/request') server.send({ id, result: { action: 'decline', content: null, _meta: null } });
  else server.send({ id, error: { code: -32601, message: 'This client cannot answer interactive Codex requests.' } });
  return true;
}

const unavailable = () => new CodexFollowupError('codex_unavailable');
const unknownOutcome = () => new CodexFollowupError('outcome_unknown');
const protocolUnavailable = () => new CodexFollowupError('remote_protocol_unavailable');
const providerUnavailable = () => new CodexFollowupError('remote_provider_unavailable');
const writerBusy = /already has an active writer/i;
const threadBusy = /active writer|active or pending|coordination lock|already in use|in progress|turn (?:changed|mismatch)|expected (?:source |latest )?turn/i;
const unsupported = /(?:method|endpoint) not found|unknown (?:method|request)|unsupported (?:request|operation)|does not support (?:this |thread\/)?sampl|requires a loaded source|sample source must be/i;
const providerError = /\b(?:model|provider)\b.*(?:unavailable|not found|unsupported|not configured)|authentication|rate limit|quota|missing (?:environment variable|api key)|unauthenticated/i;
const sampleSource = 'clovertap_text_sample';
const textConfiguration = { web_search: 'disabled' };

function samplePrompt(text: string, context: CodexFollowupInput['remoteContext']) {
  if (!context?.length) return text;
  return 'Answer the new question. The CloverTap exchanges below are conversation history.\n' +
    JSON.stringify({ previousExchanges: context, newQuestion: text });
}

async function sampleText(app: AppServer, threadId: string, predecessor: string, prompt: string) {
  let sample: ObjectValue | undefined;
  try {
    sample = record(await app.call('thread/sample', {
      threadId, expectedTurnId: predecessor, prompt, disableMcp: true,
    }, 120_000));
  } catch (error) {
    if (error instanceof RpcError) {
      if (threadBusy.test(error.message)) throw new CodexFollowupError('session_busy');
      if (error.code === -32601 || error.code === -32602 || unsupported.test(error.message)) throw protocolUnavailable();
    }
    throw providerUnavailable();
  }
  if (sample?.sourceTurnId !== predecessor) throw protocolUnavailable();
  if (sample.text === null || typeof sample.text === 'string' && (!sample.text.trim() || Buffer.byteLength(sample.text) > 256 * 1024)) {
    throw new CodexFollowupError('remote_text_only');
  }
  if (typeof sample.text !== 'string') throw protocolUnavailable();
  return sample.text;
}

function requireGrant(input: CodexFollowupInput) {
  if (input.canStart && !input.canStart()) throw new CodexFollowupError('unauthorized');
}

async function sampleFork(app: AppServer, input: CodexFollowupInput, cwd: string, sessions: string,
  sourceRollout: string, predecessor: string, prompt: string) {
  requireGrant(input);
  await latestTurn(app, input.threadId, predecessor, true);
  await verifyNoPendingWork(app, input.threadId, true);
  requireGrant(input);
  let fork: ObjectValue | undefined;
  try {
    fork = record(await app.call('thread/fork', {
      threadId: input.threadId, lastTurnId: predecessor, ephemeral: false, excludeTurns: true,
      approvalPolicy: 'never', sandbox: 'read-only', threadSource: sampleSource, config: textConfiguration,
    }));
  } catch (error) {
    if (error instanceof RpcError && threadBusy.test(error.message)) throw new CodexFollowupError('session_busy');
    if (error instanceof RpcError && providerError.test(error.message)) throw providerUnavailable();
    throw protocolUnavailable();
  }
  const thread = record(fork?.thread);
  const forkId = thread?.id;
  if (!validId(forkId) || forkId.toLowerCase() === input.threadId.toLowerCase() || thread?.forkedFromId !== input.threadId ||
      thread.threadSource !== sampleSource) throw protocolUnavailable();
  const [forkCwd, forkRollout] = await Promise.all([canonical(thread.cwd), canonical(thread.path)]);
  if (thread.ephemeral !== false || thread.parentThreadId !== null || !forkCwd || !samePath(cwd, forkCwd) ||
      !forkRollout || !within(sessions, forkRollout) || samePath(sourceRollout, forkRollout)) throw protocolUnavailable();
  const dispose = async () => {
    if (!record(await app.call('thread/archive', { threadId: forkId }, 5_000))) throw protocolUnavailable();
    // Older servers may not expose deletion. Only the verified fork created by
    // this request is a candidate, and a failed delete leaves it archived.
    await app.call('thread/delete', { threadId: forkId }, 5_000).catch(() => {});
  };
  let answer: string;
  try {
    if (field(thread.status, 'type') !== 'idle' || fork?.approvalPolicy !== 'never' ||
        field(fork?.sandbox, 'type') !== 'readOnly' ||
        record(fork?.sandbox)?.networkAccess !== false) throw protocolUnavailable();
    await latestTurn(app, forkId, predecessor, true);
    await verifyNoPendingWork(app, forkId, true);
    requireGrant(input);
    answer = await sampleText(app, forkId, predecessor, prompt);
  } catch (error) {
    await dispose().catch(() => {});
    throw error;
  }
  await dispose();
  return answer;
}

async function interactiveCommandReady(app: AppServer, cwd: string) {
  const systemRoot = process.env.SystemRoot;
  if (process.platform !== 'win32' || !systemRoot || !path.isAbsolute(systemRoot)) return false;
  const marker = 'CLOVERTAP_COMMAND_READY';
  const command = path.join(systemRoot, 'System32', 'cmd.exe');
  try {
    const check = record(await app.call('command/exec', {
      command: [command, '/d', '/c', 'echo', marker], cwd, timeoutMs: 3_000,
      sandboxPolicy: { type: 'readOnly', networkAccess: false },
    }, 7_000));
    return check?.exitCode === 0 && field(check, 'stdout')?.trim() === marker;
  } catch {
    return false;
  }
}

async function openWindowsCodexThread(threadId: string) {
  const systemRoot = process.env.SystemRoot;
  if (!systemRoot || !path.isAbsolute(systemRoot)) return false;
  const powershell = path.join(systemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  // The Windows Store runtime requires the desktop package identity for some local tools.
  // Open the existing thread so its native desktop owner can consume our shared queue.
  return runFile(powershell, ['-NoProfile', '-NonInteractive', '-Command',
    "Start-Process -ErrorAction Stop -FilePath 'codex://threads/" + threadId + "' -WindowStyle Hidden"],
  { cwd: systemRoot, windowsHide: true, timeout: 5_000 }).then(() => true, () => false);
}

export async function followUpCodexThread(input: CodexFollowupInput, offerDesktop = true): Promise<CodexFollowupResult> {
  const { threadId, text } = input;
  if (!validId(threadId) || typeof text !== 'string' || !text.trim()) throw new CodexFollowupError('session_mismatch');
  const [cwd, home] = await Promise.all([canonical(input.cwd), canonical(input.home ?? process.env.CODEX_HOME ?? path.join(homedir(), '.codex'))]);
  if (!cwd || !home) throw new CodexFollowupError('session_mismatch');
  const sessions = await canonical(path.join(home, 'sessions'));
  if (!sessions) throw new CodexFollowupError('session_not_found');
  const expected = input.rolloutPath && await canonical(input.rolloutPath);
  if (input.rolloutPath && !expected) throw new CodexFollowupError('session_mismatch');
  const owner = `${home.toLowerCase()}\0${threadId.toLowerCase()}`;
  if (owned.has(owner)) throw new CodexFollowupError('session_busy');
  owned.add(owner);
  const automatic = input.interaction?.automatic === true;
  let server: AppServer | undefined;
  let handled = false;
  let submitted = false;
  try {
    const configuredInteractive = input.interaction && process.env.CLOVERTAP_INTERACTIVE_CODEX_EXECUTABLE;
    const executable = configuredInteractive ? await verifiedExecutable(configuredInteractive) : await codexExecutable(cwd);
    if (!executable) throw input.remote ? protocolUnavailable() : unavailable();
    server = new AppServer(executable, cwd, home, input.remote === true);
    const app = server;
    const fileChanges = new Map<string, unknown>();
    const deferredInteractions: Array<{ turnId: string; request: InteractionRequest }> = [];
    let canApprove = false;
    const clientUserMessageId = validId(input.clientUserMessageId) ? input.clientUserMessageId : randomUUID();
    const finished = new Set<string>();
    const issues = new Map<string, Set<CodexFollowupIssue>>();
    let observedTurnId: string | undefined;
    let activeTurnId: string | undefined;
    let acceptedTurnId: string | undefined;
    let active = false;
    let settle = () => {};
    const discardUnauthorized = async (queuedSubmissionId: string): Promise<never> => {
      if (observedTurnId) throw unknownOutcome();
      const removed = record(await app.call('thread/queue/delete', { threadId, queuedSubmissionId }));
      if (removed?.deleted !== true || observedTurnId) throw unknownOutcome();
      submitted = false;
      throw new CodexFollowupError('unauthorized');
    };
    const queueInput = async () => {
      if (active) throw new CodexFollowupError('session_busy');
      if (input.canStart && !input.canStart()) throw new CodexFollowupError('unauthorized');
      submitted = true;
      const added = record(await app.call('thread/queue/add', { threadId, clientUserMessageId,
        input: [{ type: 'text', text, text_elements: [] }] }));
      const queued = record(added?.queuedSubmission);
      if (!validId(queued?.id) || queued.clientUserMessageId !== clientUserMessageId) throw unknownOutcome();
      if (input.stillAuthorized && !input.stillAuthorized()) return discardUnauthorized(queued.id);
      return queued.id;
    };
    const publish = (turnId: string, code: CodexFollowupIssue) => {
      try { if (input.onState) return input.onState({ turnId, code }); } catch { /* keep the native turn running */ }
      console.warn(`Codex follow-up ${turnId}: ${messages[code]}`);
    };
    const rememberIssue = (turnId: string, code: CodexFollowupIssue) => {
      const recorded = issues.get(turnId) ?? new Set<CodexFollowupIssue>();
      if (recorded.has(code)) return;
      recorded.add(code);
      issues.set(turnId, recorded);
      if (turnId === acceptedTurnId) publish(turnId, code);
    };
    const initial = record(await app.call('initialize', { clientInfo: { name: 'clovertap', version: '1.0' },
      capabilities: { experimentalApi: true, requiredHumanApproval: true } }));
    const serverHome = await canonical(initial?.codexHome);
    if (!isWindowsWriter(initial) || !serverHome || !samePath(home, serverHome)) {
      throw input.remote ? protocolUnavailable() : unavailable();
    }
    app.send({ method: 'initialized' });
    app.onEvent = (message) => {
      const params = record(message.params);
      if (typeof message.id === 'string' || typeof message.id === 'number') {
        const turnId = field(params, 'turnId') ?? activeTurnId;
        if (params?.threadId === threadId && validId(turnId) && submitted) {
          if (input.interaction && validId(params.turnId) && params.turnId === turnId) {
            const request: InteractionRequest = { method: String(message.method), params, requestId: message.id,
              canApprove, fileChanges: () => fileChanges.get(JSON.stringify([turnId, params.itemId])), reply: result => app.send({ id: message.id, result }), decline: () => { rejectInteraction(app, message); } };
            if (!acceptedTurnId && deferredInteractions.length < 8) {
              deferredInteractions.push({ turnId, request });
              return;
            }
            if (acceptedTurnId === turnId && input.interaction.show(turnId, request)) return;
          }
          rememberIssue(turnId, input.nativeTask ? 'background_interaction_required' : 'interaction_required');
        }
        try { rejectInteraction(app, message); } catch { /* disconnect is observed by the lifecycle */ }
        return;
      }
      if (params?.threadId !== threadId) return;
      if (message.method === 'serverRequest/resolved') {
        const id = params.requestId;
        if (typeof id === 'string' || typeof id === 'number') {
          const index = deferredInteractions.findIndex(({ request }) => request.requestId === id);
          if (index >= 0) deferredInteractions.splice(index, 1);
          input.interaction?.resolved(undefined, id);
        }
      }
      if (message.method === 'thread/status/changed') active = field(params.status, 'type') === 'active';
      if (message.method === 'error' && params.willRetry === false && validId(params.turnId)) {
        rememberIssue(params.turnId, 'execution_failed');
      }
      const item = record(params.item);
      if (input.interaction && validId(params.turnId)) {
        if (message.method === 'item/started' && item?.type === 'fileChange' && validId(item.id)) {
          fileChanges.set(JSON.stringify([params.turnId, item.id]), item.changes);
        } else if (message.method === 'item/fileChange/patchUpdated' && validId(params.itemId)) {
          fileChanges.set(JSON.stringify([params.turnId, params.itemId]), params.changes);
        }
      }
      if ((message.method === 'item/started' || message.method === 'item/completed') && item?.type === 'userMessage' &&
          item.clientId === clientUserMessageId && validId(params.turnId)) observedTurnId = params.turnId;
      const turn = record(params.turn);
      if (message.method === 'turn/started' && validId(turn?.id)) {
        active = true;
        activeTurnId = turn.id;
      }
      if (message.method === 'turn/completed' && validId(turn?.id) && terminal.has(field(turn, 'status') ?? '')) {
        active = false;
        if (turn.id === activeTurnId) activeTurnId = undefined;
        if (turn.status === 'failed') rememberIssue(turn.id, 'execution_failed');
        finished.add(turn.id);
        input.interaction?.resolved(turn.id);
        if (input.interaction) fileChanges.clear();
      }
      settle();
    };
    let read: ObjectValue | undefined;
    try { read = record(await app.call('thread/read', { threadId })); }
    catch (error) {
      if (error instanceof RpcError && /not found|no rollout|unknown thread/i.test(error.message)) {
        throw new CodexFollowupError('session_not_found');
      }
      throw error;
    }
    const stored = await verifyThread(read?.thread, threadId, cwd, sessions, expected);
    if (stored.status === 'active') throw new CodexFollowupError('session_busy');
    if (stored.status !== 'notLoaded') throw input.remote ? protocolUnavailable() : unavailable();
    const { id: predecessor } = await latestTurn(app, threadId, input.lastTurnId, input.remote, input.queueBehindTurn);
    await verifyNoPendingWork(app, threadId, input.remote);
    let resume: ObjectValue | undefined;
    try {
      resume = record(await app.call('thread/resume', { threadId, excludeTurns: true,
        ...(input.remote ? { config: textConfiguration } : {}) }));
    }
    catch (error) {
      if (input.remote) {
        if (error instanceof RpcError && writerBusy.test(error.message) && input.persistRemoteExchange) {
          const answer = await sampleFork(app, input, cwd, sessions, stored.rollout, predecessor,
            samplePrompt(text, input.remoteContext));
          const source = record(await app.call('thread/read', { threadId }));
          const current = await verifyThread(source?.thread, threadId, cwd, sessions, stored.rollout);
          if (current.status !== 'notLoaded') throw new CodexFollowupError('session_busy');
          await latestTurn(app, threadId, predecessor, true);
          await verifyNoPendingWork(app, threadId, true);
          requireGrant(input);
          if (active) throw new CodexFollowupError('session_busy');
          submitted = true;
          input.persistRemoteExchange({ turnId: predecessor, clientUserMessageId, text, answer });
          return { turnId: predecessor };
        }
        if (error instanceof RpcError && threadBusy.test(error.message)) throw new CodexFollowupError('session_busy');
        if (error instanceof RpcError && providerError.test(error.message)) throw providerUnavailable();
        throw protocolUnavailable();
      }
      if (error instanceof RpcError && writerBusy.test(error.message) && input.interaction && !automatic) {
        throw new CodexFollowupError('interaction_desktop_owned');
      }
      if (error instanceof RpcError && writerBusy.test(error.message) && input.allowQueue) {
        // App servers share this queue. The process that owns the thread can
        // start the queued message when eligible.
        const { status } = await latestTurn(app, threadId, predecessor, false, input.queueBehindTurn);
        if (status !== 'completed' && !input.queueBehindTurn) throw new CodexFollowupError('desktop_resume_required');
        await verifyNoPendingWork(app, threadId);
        return { queuedSubmissionId: await queueInput() };
      }
      if (error instanceof RpcError && threadBusy.test(error.message)) {
        throw new CodexFollowupError('session_busy');
      }
      throw error;
    }
    const loaded = await verifyThread(resume?.thread, threadId, cwd, sessions, stored.rollout);
    const runtimeCwd = await canonical(resume?.cwd);
    if (!runtimeCwd || !samePath(cwd, runtimeCwd) || record(resume?.thread)?.canAcceptDirectInput === false) {
      throw new CodexFollowupError('session_mismatch');
    }
    if (input.queueBehindTurn || loaded.status !== 'idle') throw new CodexFollowupError('session_busy');
    if (input.nativeTask && !input.interaction && offerDesktop && process.platform === 'win32' &&
        path.dirname(executable).split(path.sep).some(segment => segment.toLowerCase() === 'windowsapps')) {
      requireGrant(input);
      await app.close();
      owned.delete(owner);
      handled = true;
      if (await openWindowsCodexThread(threadId)) await pause(4_000);
      return followUpCodexThread(input, false);
    }
    if (!(await stat(path.join(home, 'thread-writer-locks', `${threadId}.lock`)).catch(() => undefined))?.isFile()) {
      throw input.remote ? protocolUnavailable() : unavailable();
    }
    await latestTurn(app, threadId, predecessor, input.remote);
    await verifyNoPendingWork(app, threadId, input.remote);
    if (input.remote) {
      // A sample returns text (or null for a tool call) without starting an agent
      // turn. Never put an Internet-authorized message in a desktop writer's queue.
      requireGrant(input);
      const answer = await sampleText(app, threadId, predecessor, samplePrompt(text, input.remoteContext));
      await latestTurn(app, threadId, predecessor, true);
      await verifyNoPendingWork(app, threadId, true);
      requireGrant(input);
      if (active) throw new CodexFollowupError('session_busy');
      submitted = true;
      await app.call('thread/inject_items', { threadId, items: [
        { type: 'message', role: 'user', id: `clover-remote-q-${clientUserMessageId}`, content: [{ type: 'input_text', text }] },
        { type: 'message', role: 'assistant', id: `clover-remote-a-${clientUserMessageId}`, phase: 'final_answer',
          content: [{ type: 'output_text', text: answer }] },
      ] });
      return { turnId: predecessor };
    }
    const offset = (await stat(loaded.rollout)).size;

    // turn/start is also allowed to steer. The native queue consumes its selected
    // message with idle-only admission, including when Core starts it automatically.
    const queuedSubmissionId = input.interaction ? undefined : await queueInput();
    const findAdmission = async () => observedTurnId ?? (input.nativeTask
      ? await journalAdmission(loaded.rollout, offset, clientUserMessageId, text) : undefined);
    let turnId = await findAdmission();
    if (input.interaction) {
      canApprove = await interactiveCommandReady(app, cwd);
      requireGrant(input);
      if (active) throw new CodexFollowupError('session_busy');
      const model = field(resume, 'model');
      const savedMode = record(resume?.collaborationMode);
      const savedSettings = record(savedMode?.settings);
      const savedModel = field(savedSettings, 'model');
      const plan = input.interaction.plan || (automatic && savedMode?.mode === 'plan' && !!savedModel);
      if (plan && !model && !automatic) throw unavailable();
      submitted = true;
      const result = record(await app.call('turn/start', { threadId, clientUserMessageId,
        input: [{ type: 'text', text, text_elements: [] }],
        ...(plan ? { collaborationMode: { mode: 'plan', settings: {
          model: automatic ? savedModel : model,
          reasoning_effort: (automatic ? savedSettings?.reasoning_effort : resume?.reasoningEffort) ?? null,
          developer_instructions: null,
        } } } : {}),
      }));
      turnId = field(result?.turn, 'id') ?? await findAdmission();
    }
    if (!turnId && queuedSubmissionId) {
      if (input.canStart && !input.canStart()) {
        turnId = await findAdmission();
        if (!turnId) return await discardUnauthorized(queuedSubmissionId);
      }
    }
    if (!turnId && queuedSubmissionId) {
      try {
        const started = record(await app.call('thread/queue/start', { threadId, queuedSubmissionId }));
        turnId = field(started?.turn, 'id');
      } catch (error) {
        if (!(error instanceof RpcError)) throw error;
        turnId = await findAdmission();
        if (!turnId) {
          const removed = record(await app.call('thread/queue/delete', { threadId, queuedSubmissionId }));
          if (removed?.deleted === true && !(await findAdmission())) {
            submitted = false;
            throw /active or pending/i.test(error.message) ? new CodexFollowupError('session_busy') : unavailable();
          }
        }
        turnId ??= observedTurnId;
        if (!turnId) {
          // Auto admission may delete the row before its first item is emitted.
          const ready = new Promise<void>(resolve => { settle = () => { if (observedTurnId) resolve(); }; });
          await Promise.race([ready, app.closed, pause(3_000, undefined, { ref: false })]);
          turnId = await findAdmission();
        }
      }
    }
    if (!turnId) turnId = await findAdmission();
    if (!validId(turnId) || turnId === predecessor) throw unknownOutcome();
    const startedId = turnId;
    acceptedTurnId = startedId;
    for (const entry of deferredInteractions.splice(0)) {
      if (entry.turnId !== startedId || !input.interaction?.show(startedId, entry.request)) {
        try { entry.request.decline(); } catch { /* Native transport closed. */ }
        if (entry.turnId === startedId) rememberIssue(startedId, 'background_interaction_required');
      }
    }
    const completed = new Promise<void>(resolve => {
      settle = () => { if (finished.has(startedId)) resolve(); };
      settle();
    });
    const lifecycle = async () => {
      try {
        for (const code of issues.get(startedId) ?? []) publish(startedId, code);
        if (input.nativeTask) {
          let disconnected = false;
          void app.closed.then(() => { disconnected = true; });
          while (!disconnected && !finished.has(startedId)) {
            if (await journalCompleted(loaded.rollout, offset, startedId)) return;
            await Promise.race([completed, app.closed, pause(1_000)]);
          }
        } else {
          await Promise.race([completed, app.closed]);
        }
        // Confirm the native journal contains the final state before disconnecting.
        for (let attempt = 0; attempt < 20; attempt++) {
          if (await journalCompleted(loaded.rollout, offset, startedId)) return;
          if (!finished.has(startedId)) break;
          await pause(100);
        }
        rememberIssue(startedId, 'outcome_unknown');
      } catch { rememberIssue(startedId, 'outcome_unknown'); }
      finally { input.interaction?.resolved(startedId); await app.close(); owned.delete(owner); }
    };
    handled = true;
    void lifecycle();
    return { turnId: startedId };
  } catch (error) {
    if (error instanceof CodexFollowupError) throw error;
    throw submitted ? unknownOutcome() : input.remote ? protocolUnavailable() : unavailable();
  } finally {
    if (!handled) {
      await server?.close();
      owned.delete(owner);
    }
  }
}
