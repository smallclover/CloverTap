import { createServer } from 'node:https';
import { randomUUID } from 'node:crypto';
import type { Server } from 'node:https';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { Socket } from 'node:net';
import { homedir, hostname } from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { createInterface } from 'node:readline';
import { pathToFileURL } from 'node:url';
import qrcode from 'qrcode-terminal';
import { Identity } from './identity.ts';
import type { Channel } from './identity.ts';
import { IrohSidecar, launchIroh, probeRelay } from './iroh.ts';
import type { LaunchIroh } from './iroh.ts';
import { OpenCodeUnavailable } from './opencode.ts';
import { DeepSeekHarnessUnavailable } from './deepseek-harness.ts';
import { CodexSource, codexHome, configuredTools, configureSource } from './tool-sources.ts';
import { openPairWindow } from './pair-window.ts';
import { LanListeners, localIPv4 } from './lan.ts';
import { project, selectProjects } from './projects.ts';
import { CodexInteractions } from './codex-interactions.ts';
import { CodexFollowupError, followUpCodexThread } from './codex-followup.ts';
import { FollowupRequests, followupClientMessageId, followupRequestKey, followupTextDigest } from './followup-requests.ts';
import type { FollowupReceipt } from './followup-requests.ts';
import { historyScope, RemoteHistory } from './remote-history.ts';

const v1Session = /^\/v1\/sessions\/([\w-]{1,128})$/;
const v2Session = /^\/v2\/sessions\/([a-z][a-z0-9-]{0,63})\/([a-f0-9]{24})\/([\w-]{1,128})(?:\/(activity|directory|images\/([a-f0-9]{40})))?$/;
const v2Followup = /^\/v2\/sessions\/([a-z][a-z0-9-]{0,63})\/([a-f0-9]{24})\/([\w-]{1,128})\/followups$/;
const v2Interactions = /^\/v2\/sessions\/codex\/([a-f0-9]{24})\/([\w-]{1,128})\/interactions$/;
const requestUuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[1-8][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i;
const remoteReads = new Set(['/v2/device', '/v1/sessions', '/v2/sessions']);
const desktopReads = new Set(['/v2/device', '/v2/sessions']);
const desktopThumbnailBytes = 6 * 1024 * 1024;
const pairRoute = '/v2/pair';
const unbindRoute = '/v2/device/unbind';
const taskFollowupHeader = 'x-clovertap-codex-task';
const followupQueueStatus = 'x-clovertap-followup-queue-status';
const finishedTurns = new Set(['completed', 'failed', 'interrupted']);
const followupRejections = new Map<string, readonly [number, string]>([
  ['unauthorized', [401, 'unauthorized']],
  ['session_not_found', [404, 'not_found']],
  ['session_mismatch', [409, 'session_mismatch']],
  ['session_busy', [409, 'thread_busy']],
  ['desktop_resume_required', [409, 'desktop_resume_required']],
  ['interaction_desktop_owned', [409, 'interaction_desktop_owned']],
  ['interaction_required', [409, 'interaction_required']],
  ['remote_session_unavailable', [409, 'remote_session_unavailable']],
  ['remote_protocol_unavailable', [503, 'remote_protocol_unavailable']],
  ['remote_provider_unavailable', [503, 'remote_provider_unavailable']],
  ['remote_text_only', [409, 'remote_text_only']],
  ['codex_unavailable', [503, 'codex_unavailable']],
]);

const json = (status: number, data: object) => ({ status, data });
type ReadResponse = ReturnType<typeof json> | { status: number; image: { type: string; buffer: Buffer } };

function send(res: ServerResponse, status: number, body: object): void {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(body));
}

async function followupBody(req: IncomingMessage, limit: number): Promise<Record<string, unknown> | undefined> {
  if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] ?? '') ||
      Number(req.headers['content-length']) > limit) return undefined;
  const chunks: Buffer[] = [];
  let bytes = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    bytes += chunk.length;
    if (bytes > limit) return undefined;
    chunks.push(chunk);
  }
  try {
    const body = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks)));
    if (body && typeof body === 'object' && !Array.isArray(body)) return body;
  } catch { /* Answer with the route's invalid-input response. */ }
}

export async function main(startSidecar: LaunchIroh = launchIroh, startFollowup: typeof followUpCodexThread = followUpCodexThread) {
  const { values } = parseArgs({ options: {
    project: { type: 'string', multiple: true }, lan: { type: 'string' }, port: { type: 'string', default: '47831' },
    'codex-home': { type: 'string' }, 'state-dir': { type: 'string' }, 'choose-projects': { type: 'boolean' },
    'opencode-url': { type: 'string' }, iroh: { type: 'boolean' }, 'private-stdio': { type: 'boolean' },
    'pair-window': { type: 'boolean' }, 'auto-lan': { type: 'boolean' },
  } });
  const port = Number(values.port);
  if (!/^\d+$/.test(values.port) || port < 1024 || port > 65535) throw new Error('端口必须在 1024 到 65535 之间。');
  if (values.lan && !localIPv4().some(row => row.address === values.lan)) {
    throw new Error('LAN 地址应为电脑当前网卡上的 IPv4 地址。');
  }
  const state = values['state-dir'] ?? path.join(process.env.LOCALAPPDATA || homedir(), 'AgentMonitor');
  const configured = await configuredTools(state, values['opencode-url']);
  const home = configured.find(({ id }) => id === 'codex')?.home ?? values['codex-home'] ?? codexHome();
  const roots = await selectProjects(home, state, values.project, values['choose-projects'] ?? false);
  const allProjects = roots.map(project);
  const sources = new Map(await Promise.all(configured.filter((item) => item.enabled).map(async (item) => [
    item.id, await configureSource(item.id === 'codex' ? { ...item, home } : item, allProjects),
  ] as const)));
  const codex = sources.get('codex');
  const codexSource = codex?.source instanceof CodexSource ? codex.source : undefined;
  const identity = new Identity(state);
  const followupRequests = new FollowupRequests(state);
  const interactions = new CodexInteractions();
  const remoteHistory = codexSource && new RemoteHistory(state);
  if (codexSource) {
    codexSource.logs.remoteHistory = remoteHistory;
    codexSource.logs.followupIssues = (projectId, threadId, rolloutFile) =>
      followupRequests.issues(projectId, threadId, rolloutFile);
  }
  const activeRequests = new Map<string, Promise<ReturnType<typeof json>>>();
  const activeThreads = new Set<string>();
  const projects = allProjects.map(({ id, name, parent }) => ({ id, name, parent }));
  const name = hostname() || 'Windows';
  const loopbackUrl = `https://127.0.0.1:${port}`;
  const interactive = process.stdin.isTTY && process.stdout.isTTY;
  const pipedControl = !process.stdin.isTTY && !process.stdout.isTTY &&
    process.stdin instanceof Socket && process.stdout instanceof Socket;
  const privatePipe = values['private-stdio'] && pipedControl;
  let imageRequests = 0;
  let stopping = false;
  const presenceId = randomUUID();
  const presenceWaiters = new Set<() => void>();
  let lastPresence = 0;
  let iroh: IrohSidecar | undefined;
  let customRelayCheck: { url: string; ready: boolean; until: number } | undefined;
  let probing = false;
  const irohStarted = Date.now();
  let irohWasReady = false;
  let irohListenerFailed = false;
  const availableIroh = () => {
    const endpoint = iroh?.endpoint;
    if (!endpoint?.relayUrl) return;
    if (!endpoint.customRelay || customRelayCheck?.url === endpoint.relayUrl && customRelayCheck.ready) return endpoint;
  };
  const refreshRelay = async () => {
    const endpoint = iroh?.endpoint;
    if (stopping || probing || !endpoint?.customRelay || !endpoint.relayUrl) return;
    const url = endpoint.relayUrl;
    if (customRelayCheck?.url === url && customRelayCheck.until > Date.now()) return;
    probing = true;
    try {
      const ready = await probeRelay([url]).then(() => true, () => false);
      customRelayCheck = { url, ready, until: Date.now() + (ready ? 15_000 : 3_000) };
    } finally { probing = false; }
  };
  const lan = values.lan || values['auto-lan']
    ? new LanListeners(port, (address, allowed) => listen(address, port, 'lan', allowed), { address: values.lan })
    : undefined;
  const lanUrls = () => lan?.urls ?? [];
  const device = (accessPolicy?: ReturnType<Identity['access']>) => {
    const granted = new Set(Array.from(sources.values()).flatMap(entry => [...entry.allowed]));
    const visible = new Map(projects.filter(p => granted.has(p.id)).map(p => [p.id, p]));
    for (const entry of sources.values()) {
      for (const { id, name, parent } of entry.localProjects) {
        if (!visible.has(id)) visible.set(id, { id, name, parent });
      }
    }
    const tools = Array.from(sources, ([id, entry]) => {
      const tool = entry.allowed.size !== visible.size ? { ...entry.tool, projectIds: [...entry.allowed] } : entry.tool;
      if (!accessPolicy || id !== 'codex' || !entry.allowed.size || accessPolicy.permission !== 'readWrite') return tool;
      return { ...tool, capabilities: {
        ...tool.capabilities, followup: true, codexTaskFollowup: true, codexInteractive: true, codexAutomaticFollowup: true,
      } };
    });
    const sourceStatus = Object.fromEntries(Array.from(sources, ([id, entry]) => [id,
      entry.source.status === 'ready' && !entry.list().length ? 'empty' : entry.source.status]));
    const addresses = lanUrls();
    const toolModels = Object.fromEntries(Array.from(sources, ([id, entry]) => [id, entry.model]).filter(([, model]) => model));
    return { name, projects: [...visible.values()], tools, sourceStatus, toolModels,
      lanUrls: addresses, lanUrl: addresses[0], iroh: availableIroh(), accessPolicy };
  };
  const unavailable = (status: string) => json(503, { error: status === 'indexing' ? 'indexing' : 'source_unavailable' });

  const completePairing = async (req: IncomingMessage, res: ServerResponse, channel: Channel, routeAvailable: () => boolean) => {
    const proof = await followupBody(req, 1024);
    if (stopping || !routeAvailable()) return send(res, 503, { error: 'connection_unavailable' });
    const token = identity.pair(proof, channel);
    if (!token) return send(res, 403, { error: 'invalid_or_expired_pairing' });
    const access = identity.access('Bearer ' + token, channel)!;
    return send(res, 200, { token, device: access.permission === 'none' ? { name, accessPolicy: access } : device(access) });
  };

  type Access = NonNullable<ReturnType<Identity['access']>>;
  const followup = async (req: IncomingMessage, toolId: string, projectId: string, threadId: string,
    grant: Access, authorizedDevice: () => boolean) => {
    const interactive = req.headers['x-clovertap-codex-interaction'];
    const automatic = interactive === 'auto';
    const readOnly = grant.permission === 'read';
    if (toolId !== 'codex' || !codexSource || !codex) return json(404, { error: 'not_found' });
    if (codexSource.status === 'indexing') await codex.refresh();
    if (!authorizedDevice() || stopping) return json(401, { error: 'unauthorized' });
    if (!codex.allowed.has(projectId)) return json(404, { error: 'not_found' });
    const body = await followupBody(req, 32 * 1024);
    if (readOnly && body?.checkOnly !== true) return json(403, { error: 'access_revoked' });
    if (!authorizedDevice()) return json(401, { error: 'unauthorized' });
    const requestId = typeof body?.requestId === 'string' && requestUuid.test(body.requestId) ? body.requestId.toLowerCase() : undefined;
    const text = body?.text;
    const checkOnly = body?.checkOnly === true;
    if (!requestId || typeof text !== 'string' || Object.keys(body!).length !== (checkOnly ? 3 : 2) ||
        !text.trim() || !text.isWellFormed() || [...text].length > 2000) {
      return json(400, { error: 'invalid_followup' });
    }
    const statusOnly = checkOnly || req.headers[followupQueueStatus] !== undefined;
    if (!statusOnly && interactive !== undefined && interactive !== 'plan' && interactive !== 'normal' && !automatic) {
      return json(403, { error: 'interaction_not_authorized', requestId });
    }
    if (!statusOnly && req.headers[taskFollowupHeader] !== '1') {
      return json(409, { error: 'followup_state_changed', requestId });
    }
    const key = followupRequestKey(grant.deviceId, projectId, threadId, requestId);
    const clientUserMessageId = followupClientMessageId(key);
    const textDigest = followupTextDigest(text);
    const uncertain = () => json(409, { error: 'followup_uncertain', requestId, clientUserMessageId });
    const accepted = (turnId: string) => json(202, { status: 'accepted', turnId, requestId, clientUserMessageId });
    const saveReceipt = (receipt: Exclude<FollowupReceipt, { status: 'pending' }>) => {
      try { followupRequests.finish(key, receipt); }
      catch { console.warn('无法更新手机消息回执，将通过原会话核对。'); }
    };
    // A committed pair is itself a durable receipt. A temporary inability to
    // replace the pending receipt file must not turn a saved reply into a 409.
    const acceptedFromHistory = (turnId: string) => {
      if (!statusOnly) saveReceipt({ status: 'accepted', textDigest, turnId });
      return accepted(turnId);
    };
    const queued = (queuedSubmissionId: string) => json(202, { status: 'queued', requestId, queuedSubmissionId, clientUserMessageId });
    const readReceipt = () => {
      try { return followupRequests.read(key); }
      catch (error) { if (!statusOnly) throw error; }
    };
    const replay = (receipt: FollowupReceipt | undefined) => {
      if (!receipt) return statusOnly ? uncertain() : undefined;
      if (receipt.textDigest !== textDigest) return json(409, { error: 'request_conflict', requestId });
      if (receipt.status === 'accepted') return accepted(receipt.turnId);
      if (receipt.status === 'rejected') return json(receipt.httpStatus, { error: receipt.error, requestId });
      if (receipt.status === 'pending' && !statusOnly) return activeRequests.get(key);
    };
    if (codexSource.status !== 'ready' || !codexSource.logs.session(projectId, threadId)) {
      return codexSource.status === 'ready' ? json(404, { error: 'not_found' }) : unavailable(codexSource.status);
    }
    const saved = replay(readReceipt());
    if (saved) return saved;
    await codex.refresh();
    if (!authorizedDevice() || stopping) return json(401, { error: 'unauthorized' });
    const receipt = readReceipt();
    const afterRefresh = replay(receipt);
    if (afterRefresh) return afterRefresh;
    if (receipt?.status === 'pending' || receipt?.status === 'queued') {
      const original = codexSource.status === 'ready' && codexSource.logs.session(projectId, threadId);
      if (!original || !receipt.rolloutPath || path.relative(receipt.rolloutPath, original.file) !== '') return uncertain();
      const cwd = await codexSource.logs.followupCwd(projectId, original.cwd);
      if (!authorizedDevice() || stopping) return json(401, { error: 'unauthorized' });
      const concurrent = replay(readReceipt());
      if (concurrent) return concurrent;
      if (!cwd || !codex.allowed.has(projectId) || codexSource.logs.session(projectId, threadId) !== original) return uncertain();
      const recoveredTurnId = original.followupTurn(clientUserMessageId, textDigest);
      if (!recoveredTurnId) return receipt.status === 'queued' ? queued(receipt.queuedSubmissionId) : uncertain();
      return acceptedFromHistory(recoveredTurnId);
    }
    if (statusOnly) return uncertain();
    if (codexSource.status !== 'ready') return unavailable(codexSource.status);
    const session = codexSource.logs.session(projectId, threadId);
    if (!session) return json(404, { error: 'not_found' });
    const turn = session.turns.at(-1);
    const queueBehindTurn = (!interactive || automatic) && (turn?.status === 'lastRunning' || turn?.status === 'running');
    if (!queueBehindTurn && turn?.status === 'lastRunning') return json(409, { error: 'thread_busy' });
    if (!turn || !queueBehindTurn && !finishedTurns.has(turn.status)) return json(409, { error: 'thread_state_unknown' });
    const cwd = await codexSource.logs.followupCwd(projectId, session.cwd);
    if (!cwd) return json(409, { error: 'cwd_unavailable' });
    const lastTurnId = turn.id;
    const scope = historyScope(projectId, threadId, session.file);
    const hasAccess = () => !stopping && identity.current(grant) && codex.allowed.has(projectId) &&
      codexSource.status === 'ready' && codexSource.logs.session(projectId, threadId) === session;
    const canStart = () => {
      const latest = session.turns.at(-1);
      return authorizedDevice() && hasAccess() && latest?.id === lastTurnId && (queueBehindTurn || finishedTurns.has(latest.status));
    };
    if (!authorizedDevice() || stopping) return json(401, { error: 'unauthorized' });
    const concurrent = replay(readReceipt());
    if (concurrent) return concurrent;
    if (activeThreads.has(threadId) || !canStart()) return json(409, { error: 'thread_busy' });
    if (!followupRequests.claim(key, textDigest, session.file)) return replay(readReceipt()) ?? uncertain();
    activeThreads.add(threadId);
    const owner = identity.interactionOwner(grant);
    const dispatch = async () => {
      let result: Awaited<ReturnType<typeof startFollowup>>;
      try {
        result = await startFollowup({ threadId, cwd, text, home, rolloutPath: session.file, lastTurnId,
          clientUserMessageId, allowQueue: true, canStart, stillAuthorized: () => authorizedDevice() && hasAccess(),
          nativeTask: true, queueBehindTurn,
          ...(interactive && !queueBehindTurn ? { interaction: {
            plan: interactive === 'plan',
            automatic,
            show: (turnId, request) => interactions.show(scope, owner, turnId, request, hasAccess),
            resolved: (turnId, id) => interactions.resolved(scope, owner, turnId, id),
          } } : {}),
          onState: ({ turnId, code }) => {
            try {
              const issues = followupRequests.recordIssue(projectId, threadId, session.file, turnId, code);
              const current = codexSource.logs.session(projectId, threadId);
              if (current?.file === session.file) current.applyFollowupIssues(issues);
            } catch { console.error('无法保存手机追问结果。'); }
          } });
      } catch (error) {
        if (!(error instanceof CodexFollowupError) || error.uncertain) return uncertain();
        const [httpStatus, code] = followupRejections.get(error.code) ?? [503, 'codex_unavailable'];
        saveReceipt({ status: 'rejected', textDigest, httpStatus, error: code });
        return json(httpStatus, { error: code, requestId });
      }
      if ('queuedSubmissionId' in result) {
        const { queuedSubmissionId } = result;
        if (typeof queuedSubmissionId !== 'string' || !queuedSubmissionId) return uncertain();
        saveReceipt({ status: 'queued', textDigest, rolloutPath: session.file, queuedSubmissionId });
        return queued(queuedSubmissionId);
      }
      if (typeof result.turnId !== 'string' || !result.turnId) return uncertain();
      if (session.followupTurn(clientUserMessageId, textDigest) === result.turnId) return acceptedFromHistory(result.turnId);
      saveReceipt({ status: 'accepted', textDigest, turnId: result.turnId });
      return accepted(result.turnId);
    };
    const pending = dispatch().catch(uncertain).finally(() => {
      activeRequests.delete(key);
      activeThreads.delete(threadId);
    });
    activeRequests.set(key, pending);
    return pending;
  };

  const read = async (url: URL, accepts: () => boolean, metadata = device): Promise<ReadResponse> => {
    if (url.pathname === '/v2/device') return json(200, { device: metadata() });
    if (url.pathname === '/v2/sessions') {
      const list = Array.from(sources.values()).flatMap((entry) => entry.list());
      list.sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
      return json(200, { sessions: list, device: metadata() });
    }
    if (url.pathname === '/v1/sessions') {
      if (!codex) return json(200, { sessions: [] });
      if (codex.source.status !== 'ready') return unavailable(codex.source.status);
      const list = codex.list().map(({ modelId, modelFamily, modelSource, actualModelId, actualModelFamily, ...summary }) => summary);
      return json(200, { sessions: list });
    }
    const v2 = v2Session.exec(url.pathname);
    if (v2) {
      const [, toolId, project, session, subroute, attachment] = v2;
      const entry = sources.get(toolId);
      if (!entry?.allowed.has(project)) return json(404, { error: 'not_found' });
      const { source, scopeVersion } = entry;
      if (source.status !== 'ready') return unavailable(source.status);
      const scopeCurrent = () => entry.allowed.has(project) && entry.scopeVersion === scopeVersion;
      if (subroute === 'activity') {
        const activity = await source.activity(project, session);
        if (!accepts()) return json(401, { error: 'unauthorized' });
        if (!scopeCurrent()) return json(404, { error: 'not_found' });
        return activity ? json(200, activity) : json(404, { error: 'not_found' });
      }
      if (subroute === 'directory') {
        const before = url.searchParams.get('before');
        if (before !== null && !/^\d{1,8}$/.test(before)) return json(400, { error: 'invalid_cursor' });
        const cursor = before === null ? undefined : Number(before);
        const directory = await source.directory(project, session, cursor);
        if (!accepts()) return json(401, { error: 'unauthorized' });
        if (!scopeCurrent()) return json(404, { error: 'not_found' });
        return directory ? json(200, directory) : json(404, { error: 'not_found' });
      }
      if (attachment) {
        if (imageRequests >= 4) return json(503, { error: 'image_busy' });
        imageRequests++;
        try {
          const image = await source.attachment(project, session, attachment, url.searchParams.get('size') === 'original');
          if (!accepts()) return json(401, { error: 'unauthorized' });
          if (!scopeCurrent()) return json(404, { error: 'not_found' });
          if (!image) return json(404, { error: 'image_unavailable' });
          return { status: 200, image };
        } finally { imageRequests--; }
      }
      const after = url.searchParams.get('after') ?? undefined;
      const before = url.searchParams.get('before') ?? undefined;
      const around = url.searchParams.get('around') ?? undefined;
      if ([after, before, around].filter(Boolean).length > 1) return json(400, { error: 'invalid_cursor' });
      const detail = await source.detail(project, session, { after, before, around });
      if (!accepts()) return json(401, { error: 'unauthorized' });
      if (!scopeCurrent()) return json(404, { error: 'not_found' });
      return detail ? json(200, detail) : json(404, { error: 'not_found' });
    }
    const route = v1Session.exec(url.pathname);
    if (route) {
      if (!codex) return json(404, { error: 'not_found' });
      if (codex.source.status !== 'ready') return unavailable(codex.source.status);
      const after = url.searchParams.get('after') ?? undefined;
      const before = url.searchParams.get('before') ?? undefined;
      if (after && before) return json(400, { error: 'invalid_cursor' });
      const owner = codex.list().find((row) => row.id === route[1])?.projectId;
      if (!owner) return json(404, { error: 'not_found' });
      const detail = await codex.source.detail(owner, route[1], { after, before });
      if (detail) {
        const turns = detail.turns.map(({ modelId, modelFamily, modelSource, actualModelId, actualModelFamily, messages, ...turn }) => ({
          ...turn, messages: messages.map(({ modelId, modelFamily, modelSource, actualModelId, actualModelFamily, ...message }) => message),
        }));
        return json(200, { ...detail, turns });
      }
    }
    return json(404, { error: 'not_found' });
  };

  const handle = async (req: IncomingMessage, res: ServerResponse, channel: Channel, routeAvailable: () => boolean) => {
    const target = req.url ?? '/';
    if (!target.startsWith('/') || target.startsWith('//') || target.includes('\\')) {
      return send(res, 400, { error: 'invalid_request' });
    }
    const route = target.split('?', 1)[0];
    const url = new URL(target, loopbackUrl);
    if (channel === 'remote') {
      if (req.method === 'GET') {
        if (req.headers['transfer-encoding'] || (req.headers['content-length'] ?? '0') !== '0') {
          return send(res, 400, { error: 'invalid_request' });
        }
        if (!remoteReads.has(route) && !v1Session.test(route) && !v2Session.test(route) && !v2Interactions.test(route)) {
          return send(res, 404, { error: 'not_found' });
        }
      } else {
        const allowed = req.method === 'POST' && (target === pairRoute || target === unbindRoute ||
          v2Followup.exec(target)?.[1] === 'codex' || v2Interactions.test(target));
        if (!allowed) return send(res, 405, { error: 'method_not_allowed' });
        if (req.headers.expect) return send(res, 417, { error: 'invalid_request' });
      }
    }
    if (req.method === 'POST' && target === pairRoute) return completePairing(req, res, channel, routeAvailable);
    if (route === '/v1/pair' || route === '/v2/pair/remote' || route === '/v2/device/authorize-followup') {
      return send(res, 404, { error: 'not_found' });
    }
    const authorization = req.headers.authorization;
    const access = identity.access(authorization, channel);
    if (!access) return send(res, 401, { error: 'unauthorized' });
    const revoked = () => send(res, 403, { error: 'access_revoked' });
    if (access.permission === 'none') return revoked();
    const accepts = () => !stopping && routeAvailable() && identity.access(authorization, channel) === access;
    const rejectChanged = () => {
      if (stopping || !routeAvailable()) return send(res, 503, { error: 'connection_unavailable' });
      return identity.access(authorization, channel) ? revoked() : send(res, 401, { error: 'unauthorized' });
    };
    const connected = () => {
      try { identity.connected(access); }
      catch { console.warn('无法保存手机最近连接时间。'); }
    };
    const reply = (status: number, data: object) => {
      if (status >= 200 && status < 300) connected();
      return send(res, status, data);
    };
    if (req.method === 'GET' && url.pathname === '/v2/device') {
      lastPresence = Date.now();
      const respond = () => {
        const current = identity.access(authorization, channel);
        if (!current) return send(res, 401, { error: 'unauthorized' });
        if (current.permission === 'none') return revoked();
        if (!routeAvailable()) return send(res, 503, { error: 'connection_unavailable' });
        if (stopping) return send(res, 200, { presenceId, stopped: true });
        return reply(200, { presenceId, device: device(current) });
      };
      if (stopping || url.searchParams.get('watch') !== presenceId) return respond();

      const until = Date.now() + 6_000;
      const cleanup = () => {
        clearInterval(timer);
        presenceWaiters.delete(finish);
        res.off('close', cleanup);
      };
      const finish = () => {
        cleanup();
        if (res.destroyed) return;
        try { respond(); }
        catch { send(res, 500, { error: 'request_failed' }); }
      };
      const timer = setInterval(() => {
        if (Date.now() >= until || !accepts()) finish();
      }, 500).unref();
      presenceWaiters.add(finish);
      res.once('close', cleanup);
      return;
    }
    if (req.method === 'POST' && url.pathname === unbindRoute) {
      identity.removePhone(access.deviceId);
      interactions.retireRevoked();
      return send(res, 200, { revoked: true });
    }
    const interaction = v2Interactions.exec(url.pathname);
    if (interaction && (req.method === 'GET' || req.method === 'POST')) {
      if (access.permission !== 'readWrite') return revoked();
      const [, projectId, threadId] = interaction;
      if (!codex?.allowed.has(projectId) || codexSource?.status !== 'ready') return send(res, 404, { error: 'not_found' });
      const session = codexSource.logs.session(projectId, threadId);
      if (!session) return send(res, 404, { error: 'not_found' });
      const scope = historyScope(projectId, threadId, session.file);
      const owner = identity.interactionOwner(access);
      if (req.method === 'GET') {
        const id = url.searchParams.get('id');
        if (!id) return reply(200, { pending: interactions.list(scope, owner) });
        const result = interactions.reply(scope, owner, { id }, true);
        return reply( 'error' in result ? 404 : 200, result);
      }
      const body = await followupBody(req, 28 * 1024);
      if (!accepts()) return rejectChanged();
      if (!body || !requestUuid.test(typeof body.id === 'string' ? body.id : '')) return send(res, 400, { error: 'interaction_invalid' });
      const result = interactions.reply(scope, owner, body);
      return reply( 'error' in result ? 409 : 200, result);
    }
    const write = req.method === 'POST' ? v2Followup.exec(url.pathname) : null;
    if (write) {
      if (access.permission === 'readWrite') res.setTimeout(70_000);
      const response = await followup(req, write[1], write[2], write[3], access, accepts);
      if (!accepts()) return rejectChanged();
      return reply(response.status, response.data);
    }
    if (req.method !== 'GET') return send(res, 405, { error: 'method_not_allowed' });
    const response = await read(url, accepts, () => device(access));
    if (!accepts()) return rejectChanged();
    if ('image' in response) {
      connected();
      const { buffer, type } = response.image;
      res.writeHead(response.status, { 'Content-Type': type, 'Content-Length': buffer.length,
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
      return res.end(buffer);
    }
    return reply(response.status, response.data);
  };

  let remoteServer: Server | undefined;
  async function listen(address: string, listenPort: number, channel: Channel,
    allowed: (peer: string | undefined) => boolean) {
    const request = (req: IncomingMessage, res: ServerResponse) => {
      if (!allowed(req.socket.remoteAddress)) return send(res, 403, { error: 'local_connection_required' });
      void handle(req, res, channel, () => allowed(req.socket.remoteAddress)).catch((error) => {
        if (res.headersSent || res.destroyed) return res.destroy();
        if (error instanceof OpenCodeUnavailable || error instanceof DeepSeekHarnessUnavailable) return send(res, 503, { error: 'source_unavailable' });
        send(res, 500, { error: 'request_failed' });
      });
    };
    const server = createServer({ key: identity.key, cert: identity.cert, handshakeTimeout: 8000,
      headersTimeout: 8000, requestTimeout: 10000 }, request);
    if (channel === 'remote') {
      server.on('checkContinue', request);
      server.maxConnections = 32;
      server.setTimeout(30000, (socket) => socket.destroy());
    }
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(listenPort, address, () => {
        server.removeListener('error', reject);
        resolve();
      });
    });
    return server;
  }
  await lan?.refresh();
  const networkTimer = setInterval(() => {
    void lan?.refresh();
    void refreshRelay();
  }, 2_000).unref();
  const interactionTimer = setInterval(() => interactions.retireRevoked(), 1_000).unref();
  const timers = Array.from(sources.values(), ({ refresh, interval }) => {
    void refresh();
    return setInterval(() => void refresh(true), interval);
  });
  const sourceNames = device().tools.map(({ name }) => name).join('、') || '无';
  const listeners = lanUrls();
  console.log(`三叶窗（CloverTap）已启动${listeners.length ? '，监听 ' + listeners.join(' 和 ') : ''}。已配置来源 ${sourceNames}。`);
  console.log(`已共享项目 ${projects.length ? projects.map((item) => item.name).join('、') : '尚未共享项目'}`);
  console.log('输入 pair-window 打开手机配对窗口，revoke 撤销全部手机授权，quit 退出。');
  if (values.iroh) console.log('正在启动 Iroh 远程入口。');

  let desktopLanguage = process.env.CLOVERTAP_UI_LANGUAGE;
  let pairWindow: ReturnType<typeof openPairWindow> | undefined;
  const closePairWindow = () => {
    const window = pairWindow;
    pairWindow = undefined;
    try { window?.close(); } catch { console.error('无法关闭配对窗口。'); }
  };
  const issue = () => {
    const urls = lanUrls();
    const endpoint = availableIroh();
    if (!stopping && (urls.length || endpoint)) return identity.invite(urls, endpoint);
  };
  const showPairWindow = () => {
    if (stopping) return;
    try {
      pairWindow = openPairWindow({
        stateDirectory: state,
        language: desktopLanguage,
        issue,
        update: (code) => identity.describeInvite(code, lanUrls(), availableIroh()),
        cancel: (code) => identity.cancelInvite(code),
        snapshotPath: process.env.CLOVERTAP_PAIR_SNAPSHOT,
      });
    } catch { console.error('无法打开扫码配对窗口。'); }
  };

  function invite() {
    if (!interactive && !privatePipe) {
      console.log(JSON.stringify({ type: 'pairing_error', command: 'pair', error: 'private_output_required' }));
      return;
    }
    const code = issue();
    if (!code) {
      console.log(JSON.stringify({ type: 'pairing_error', command: 'pair', error: 'connection_unavailable' }));
      return;
    }
    if (privatePipe) {
      process.stdout.write(`${code}\n`);
      return;
    }
    qrcode.setErrorLevel('Q');
    qrcode.generate(code, { small: true }, (art: string) => {
      const rows = art.trimEnd().split('\n');
      const quiet = '█'.repeat(rows[0].length + 8);
      const lines = [quiet, quiet, ...rows.map((row) => `████${row}████`), quiet, quiet];
      console.log(lines.map((row) => `\x1b[97;40m${row}\x1b[0m`).join('\n'));
    });
    console.log(`配对码五分钟内有效，只能使用一次。如需手动输入，请复制下方整行。\n${code}`);
  }
  if (interactive && lanUrls().length && !values['pair-window'] && !identity.paired) invite();
  const terminal = createInterface({ input: process.stdin });
  const stop = () => {
    if (stopping) return;
    stopping = true;
    const notifyPhones = presenceWaiters.size > 0 || Date.now() - lastPresence < 8_000;
    for (const finish of presenceWaiters) finish();
    closePairWindow();
    timers.forEach(clearInterval);
    clearInterval(interactionTimer);
    try { identity.flushConnections(); }
    catch { console.warn('无法保存手机最近连接时间。'); }
    interactions.retireRevoked();
    terminal.close();
    clearInterval(networkTimer);
    const closeListeners = () => {
      iroh?.stop();
      lan?.stop();
      remoteServer?.close();
      remoteServer?.closeAllConnections();
    };
    // Let TLS writes reach the phone through the Iroh forwarding stream.
    if (notifyPhones) setTimeout(closeListeners, 350);
    else closeListeners();
  };
  let desktopThumbnails = 0;
  const desktopRead = async (command: string) => {
    if (!privatePipe || stopping || command.length > 4096) return;
    let input;
    try { input = JSON.parse(command); } catch { return; }
    const { id, path: target } = input ?? {};
    if (typeof id !== 'string' || !id.trim() || id.length > 128 || /[\x00-\x1f\x7f]/.test(id)) return;
    const reply = ({ status, data }: ReturnType<typeof json>, written?: () => void) => {
      if (stopping) { written?.(); return; }
      process.stdout.write(`${JSON.stringify({ type: 'desktop-read', id, status, data })}\n`, written);
    };
    if (typeof target !== 'string' || target.length > 2048 || /[\x00-\x1f\x7f#]/.test(target) ||
        Object.keys(input).some((key) => key !== 'id' && key !== 'path')) return reply(json(400, { error: 'invalid_request' }));
    if (target === '/v2/tool-status') return reply(json(200, { device: device() }));
    const route = target.split('?', 1)[0];
    const session = v2Session.exec(route);
    if (!desktopReads.has(route) && !session) return reply(json(404, { error: 'not_found' }));
    const url = new URL(target, loopbackUrl);
    let written: (() => void) | undefined;
    if (session?.[5]) {
      const query = [...url.searchParams];
      if (query.length && (query.length !== 1 || query[0][0] !== 'size' || query[0][1] !== 'thumb')) {
        return reply(json(400, { error: 'invalid_image_size' }));
      }
      if (desktopThumbnails >= 2 || process.stdout.writableNeedDrain) return reply(json(503, { error: 'image_busy' }));
      desktopThumbnails++;
      // Retain the slot until stdout flushes the response, including for a slow reader.
      written = () => { desktopThumbnails--; };
    }
    let response: ReturnType<typeof json>;
    try {
      const result = await read(url, () => !stopping);
      if ('data' in result) response = result;
      else {
        const { buffer, type } = result.image;
        response = buffer.length > desktopThumbnailBytes ? json(413, { error: 'image_too_large' }) :
          json(200, { mime: type, base64: buffer.toString('base64') });
      }
    } catch (error) {
      response = error instanceof OpenCodeUnavailable || error instanceof DeepSeekHarnessUnavailable
        ? json(503, { error: 'source_unavailable' }) : json(500, { error: 'request_failed' });
    }
    reply(response, written);
  };
  terminal.on('line', (line) => {
    const input = line.trim();
    const language = privatePipe && /^ui-locale (zh|en|ja)$/.exec(input)?.[1];
    if (language) {
      desktopLanguage = language;
      pairWindow?.setLanguage(language);
      return;
    }
    if (/^desktop-read\s/i.test(input)) {
      void desktopRead(input.slice('desktop-read'.length).trimStart());
      return;
    }
    const privateCommand = /^(manage-phones)\s/i.exec(input)?.[1].toLowerCase();
    if (privateCommand) {
      if (!privatePipe || stopping || input.length > 4096) return;
      let request;
      try { request = JSON.parse(input.slice(privateCommand.length)); } catch { return; }
      const id = request?.id;
      if (typeof id !== 'string' || !id.trim() || id.length > 128 || /[\x00-\x1f\x7f]/.test(id)) return;
      const only = (...fields: string[]) => Object.keys(request).every(key => key === 'id' || fields.includes(key));
      const manage = () => {
        const { op, phoneId, value, channel } = request;
        const result = () => json(200, { phones: identity.phones() });
        if (op === 'list' && only('op')) return result();
        if (op === 'revokeAll' && only('op')) { identity.revokeAll(); interactions.retireRevoked(); return result(); }
        if (op === 'unbindAll' && only('op')) {
          identity.unbindAll();
          interactions.retireRevoked();
          closePairWindow();
          return result();
        }
        if (typeof phoneId === 'string' && (
            op === 'rename' && only('op', 'phoneId', 'value') && identity.renamePhone(phoneId, value) ||
            op === 'permission' && only('op', 'phoneId', 'channel', 'value') && identity.setPhonePermission(phoneId, channel, value) ||
            op === 'revoke' && only('op', 'phoneId') && identity.revokePhone(phoneId) ||
            op === 'remove' && only('op', 'phoneId') && identity.removePhone(phoneId))) {
          interactions.retireRevoked();
          return result();
        }
        return json(400, { error: 'invalid_request' });
      };
      let reply;
      try { reply = manage(); } catch { reply = json(500, { error: 'request_failed' }); }
      process.stdout.write(JSON.stringify({ type: privateCommand, id, ...reply }) + "\n");
      return;
    }
    const [command, argument] = input.toLowerCase().split(/\s+/);
    if (argument) return;
    switch (command) {
      case 'pair': invite(); break;
      case 'pair-window': showPairWindow(); break;
      case 'desktop-status': {
        const endpoint = availableIroh();
        irohWasReady ||= !!endpoint;
        if (pipedControl) process.stdout.write(JSON.stringify({
          type: 'desktop-status', lanUrls: lanUrls(), iroh: !!endpoint, relay: !!endpoint?.relayUrl,
          remoteState: !values.iroh ? 'disabled' : endpoint ? 'ready' :
            !irohWasReady && !irohListenerFailed && Date.now() - irohStarted < 20_000 ? 'starting' : 'unavailable',
        }) + '\n');
        break;
      }
      case 'revoke':
        try { identity.revokeAll(); interactions.retireRevoked(); console.log('已撤销全部手机授权。'); }
        catch { console.error('无法保存撤销结果，请检查授权文件后重试。'); }
        break;
      case 'quit': stop(); break;
    }
  });
  if (privatePipe) terminal.once('close', stop);
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  process.once('exit', () => { closePairWindow(); iroh?.stop(); remoteHistory?.close(); });
  if (values['pair-window']) showPairWindow();

  if (values.iroh) {
    try {
      const remote = await listen('127.0.0.1', 0, 'remote', (peer) => peer === '127.0.0.1');
      remoteServer = remote;
      if (stopping) { remote.close(); return; }
      const address = remote.address();
      if (!address || typeof address === 'string') throw new Error('回环端口不可用');
      iroh = new IrohSidecar(path.resolve(state, 'iroh'), address.port, startSidecar);
      iroh.start();
    } catch {
      irohListenerFailed = true;
      console.error('Iroh 回环入口启动失败。已配置的局域网入口仍可使用。');
    }
  }
}

if (import.meta.main ?? (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url)) {
  main().catch((error: Error) => { console.error(error.message); process.exitCode = 1; });
}
