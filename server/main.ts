import { createServer } from 'node:https';
import type { Server } from 'node:https';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { BlockList, Socket } from 'node:net';
import { homedir, hostname, networkInterfaces } from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { createInterface } from 'node:readline';
import { pathToFileURL } from 'node:url';
import qrcode from 'qrcode-terminal';
import { Identity } from './identity.ts';
import type { PairingPurpose, PairingScope } from './identity.ts';
import { IrohSidecar, launchIroh } from './iroh.ts';
import type { LaunchIroh } from './iroh.ts';
import { OpenCodeUnavailable } from './opencode.ts';
import { DeepSeekHarnessUnavailable } from './deepseek-harness.ts';
import { CodexSource, codexHome, configuredTools, configureSource } from './tool-sources.ts';
import { openRemotePairWindow } from './pair-window.ts';
import { project, selectProjects } from './projects.ts';
import { CodexFollowupError, followUpCodexThread } from './codex-followup.ts';
import { FollowupRequests, followupClientMessageId, followupRequestKey, followupTextDigest } from './followup-requests.ts';
import type { FollowupReceipt } from './followup-requests.ts';
import { historyScope, RemoteHistory } from './remote-history.ts';
import type { RemoteExchange } from './codex-followup.ts';

const v1Session = /^\/v1\/sessions\/([\w-]{1,128})$/;
const v2Session = /^\/v2\/sessions\/([a-z][a-z0-9-]{0,63})\/([a-f0-9]{24})\/([\w-]{1,128})(?:\/(activity|directory|images\/([a-f0-9]{40})))?$/;
const v2Followup = /^\/v2\/sessions\/([a-z][a-z0-9-]{0,63})\/([a-f0-9]{24})\/([\w-]{1,128})\/followups$/;
const requestUuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[1-8][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i;
const remoteReads = new Set(['/v2/device', '/v1/sessions', '/v2/sessions']);
const desktopReads = new Set(['/v2/device', '/v2/sessions']);
const desktopThumbnailBytes = 6 * 1024 * 1024;
const remotePair = '/v2/pair/remote';
const followupAuthorization = '/v2/device/authorize-followup';
const followupQueueOptIn = 'x-clovertap-followup-queue';
const followupQueueStatus = 'x-clovertap-followup-queue-status';
const finishedTurns = new Set(['completed', 'failed', 'interrupted']);
const followupRejections = new Map<string, readonly [number, string]>([
  ['unauthorized', [401, 'unauthorized']],
  ['session_not_found', [404, 'not_found']],
  ['session_mismatch', [409, 'session_mismatch']],
  ['session_busy', [409, 'thread_busy']],
  ['desktop_resume_required', [409, 'desktop_resume_required']],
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

async function pairingBody(req: IncomingMessage): Promise<{ code?: unknown; deviceName?: unknown } | undefined> {
  if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] ?? '')) return undefined;
  const chunks: Buffer[] = [];
  let bytes = 0;
  for await (const chunk of req) {
    bytes += chunk.length;
    if (bytes > 1024) { req.destroy(); return undefined; }
    chunks.push(chunk);
  }
  try { return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks))); } catch { return undefined; }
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
    'pair-window': { type: 'boolean' },
  } });
  if (values['pair-window'] && !values.iroh) throw new Error('--pair-window 需要同时启用 --iroh。');
  const port = Number(values.port);
  if (!/^\d+$/.test(values.port) || port < 1024 || port > 65535) throw new Error('端口必须在 1024 到 65535 之间。');
  const lan = values.lan;
  const addresses = Object.values(networkInterfaces()).flatMap((list) => list ?? []);
  const lanInterface = addresses.find((address) => address.family === 'IPv4' && !address.internal && address.address === lan);
  if (lan && !lanInterface) {
    throw new Error('LAN 地址应为电脑当前网卡上的 IPv4 地址。');
  }
  const lanSubnet = new BlockList();
  if (lanInterface?.cidr) lanSubnet.addSubnet(lanInterface.address, Number(lanInterface.cidr.split('/')[1]), 'ipv4');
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
  const usbUrl = `https://127.0.0.1:${port}`;
  const lanUrl = lan ? `https://${lan}:${port}` : undefined;
  const interactive = process.stdin.isTTY && process.stdout.isTTY;
  const pipedControl = !process.stdin.isTTY && !process.stdout.isTTY &&
    process.stdin instanceof Socket && process.stdout instanceof Socket;
  const privatePipe = values['private-stdio'] && pipedControl;
  let imageRequests = 0;
  let stopping = false;
  let iroh: IrohSidecar | undefined;
  const device = (authorization?: string, local = false, remote = false, desktop = false) => {
    const visible = new Map(projects.map(p => [p.id, p]));
    for (const entry of sources.values()) {
      for (const { id, name, parent } of entry.localProjects) {
        if (!visible.has(id)) visible.set(id, { id, name, parent });
      }
    }
    const tools = Array.from(sources, ([id, entry]) => {
      const tool = visible.size > projects.length ? { ...entry.tool, projectIds: [...entry.allowed] } : entry.tool;
      if ((!local && !remote) || id !== 'codex' || !entry.allowed.size) return tool;
      return { ...tool, capabilities: {
        ...tool.capabilities,
        ...(iroh?.endpoint ? { remoteFollowupPairing: true } : {}),
        ...(identity.followupDevice(authorization, remote) ? {
          followup: true,
          ...(identity.followupDevice(authorization, true) ? { safeFollowup: true } : {}),
        } :
          local && privatePipe && identity.accepts(authorization) ? { followupPairing: true } : {}),
      } };
    });
    const sourceStatus = Object.fromEntries(Array.from(sources, ([id, entry]) => [id,
      !desktop && entry.source.status === 'ready' && !entry.list().length ? 'empty' : entry.source.status]));
    return { name, projects: [...visible.values()], tools, sourceStatus, iroh: iroh?.endpoint };
  };
  const unavailable = (status: string) => json(503, { error: status === 'indexing' ? 'indexing' : 'source_unavailable' });

  const completePairing = async (req: IncomingMessage, res: ServerResponse, purpose: PairingPurpose, legacy = false, local = false) => {
    const body = await pairingBody(req);
    const token = identity.pair(body?.code, purpose, body?.deviceName);
    if (token) return send(res, 200, legacy ? { token } : { token, device: device(`Bearer ${token}`, local, purpose === 'remote') });
    return send(res, 403, { error: 'invalid_or_expired_pairing' });
  };

  const followup = async (req: IncomingMessage, toolId: string, projectId: string, threadId: string, remote: boolean) => {
    const grant = identity.followupGrant(req.headers.authorization, remote);
    if (!grant) return json(403, { error: 'followup_not_authorized' });
    // Use the same grant throughout the request, including after downgrade and regrant.
    const authorizedDevice = () => identity.followupGrant(req.headers.authorization, remote) === grant;
    const secure = grant.permission === 'text';
    const allowQueue = !secure && req.headers[followupQueueOptIn] === '1';
    if (toolId !== 'codex' || !codexSource || !codex?.allowed.has(projectId)) return json(404, { error: 'not_found' });
    if (secure && !remoteHistory) return json(503, { error: 'remote_protocol_unavailable' });
    const body = await followupBody(req, 32 * 1024);
    if (!authorizedDevice()) return json(401, { error: 'unauthorized' });
    const requestId = typeof body?.requestId === 'string' && requestUuid.test(body.requestId) ? body.requestId.toLowerCase() : undefined;
    const text = body?.text;
    const checkOnly = body?.checkOnly === true;
    if (!requestId || typeof text !== 'string' || Object.keys(body!).length !== (checkOnly ? 3 : 2) ||
        !text.trim() || !text.isWellFormed() || [...text].length > 2000) {
      return json(400, { error: 'invalid_followup' });
    }
    const statusOnly = checkOnly || req.headers[followupQueueStatus] !== undefined;
    const key = followupRequestKey(grant.digest, projectId, threadId, requestId);
    const clientUserMessageId = followupClientMessageId(key);
    const textDigest = followupTextDigest(text);
    const uncertain = () => json(409, { error: 'followup_uncertain', requestId, clientUserMessageId });
    const accepted = (turnId: string) => json(202, { status: 'accepted', turnId, requestId, clientUserMessageId });
    // A committed pair is itself a durable receipt. A temporary inability to
    // replace the pending receipt file must not turn a saved reply into a 409.
    const acceptedFromHistory = (turnId: string) => {
      try { followupRequests.finish(key, { status: 'accepted', textDigest, turnId }); }
      catch { console.warn('问答已保存，将通过会话历史核对发送回执。'); }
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
    if (turn?.status === 'lastRunning') return json(409, { error: 'thread_busy' });
    if (!turn || !finishedTurns.has(turn.status)) return json(409, { error: 'thread_state_unknown' });
    const cwd = await codexSource.logs.followupCwd(projectId, session.cwd);
    if (!cwd) return json(409, { error: 'cwd_unavailable' });
    const lastTurnId = turn.id;
    const scope = historyScope(projectId, threadId, session.file);
    const canStart = () => {
      const current = codexSource.logs.session(projectId, threadId);
      const latest = current?.turns.at(-1);
      return !stopping && !!authorizedDevice() && codex.allowed.has(projectId) &&
        codexSource.status === 'ready' && current === session && latest?.id === lastTurnId && finishedTurns.has(latest.status);
    };
    if (!authorizedDevice() || stopping) return json(401, { error: 'unauthorized' });
    const concurrent = replay(readReceipt());
    if (concurrent) return concurrent;
    if (activeThreads.has(threadId) || !canStart()) return json(409, { error: 'thread_busy' });
    if (!followupRequests.claim(key, textDigest, session.file)) return replay(readReceipt()) ?? uncertain();
    activeThreads.add(threadId);
    const dispatch = async () => {
      let result: Awaited<ReturnType<typeof startFollowup>>;
      try {
        result = await startFollowup({ threadId, cwd, text, home, rolloutPath: session.file, lastTurnId,
          clientUserMessageId, allowQueue, canStart, stillAuthorized: authorizedDevice, ...(secure && remoteHistory ? {
            remote: true,
            remoteContext: remoteHistory.list(scope).filter(row => session.byId.has(row.turnId)).slice(-8)
              .map(({ text, answer }) => ({ text: text.slice(0, 4096), answer: answer.slice(0, 8192) })),
            persistRemoteExchange(exchange: RemoteExchange) {
              if (!canStart()) throw new CodexFollowupError('session_busy');
              if (exchange.turnId !== lastTurnId || exchange.clientUserMessageId !== clientUserMessageId ||
                  exchange.text !== text || !exchange.answer.trim()) throw new CodexFollowupError('session_mismatch');
              remoteHistory.save(scope, exchange);
              session.applyRemoteHistory(remoteHistory.list(scope));
            },
          } : {}),
          onState: ({ turnId, code }) => {
            try {
              const issues = followupRequests.recordIssue(projectId, threadId, session.file, turnId, code);
              const current = codexSource.logs.session(projectId, threadId);
              if (current?.file === session.file) current.applyFollowupIssues(issues);
            } catch { console.error('无法保存手机追问结果。'); }
          } });
      } catch (error) {
        if (!(error instanceof CodexFollowupError) || error.uncertain) return uncertain();
        const rejection = !allowQueue && error.code === 'desktop_resume_required' ? 'session_busy' : error.code;
        const [httpStatus, code] = followupRejections.get(rejection) ?? [503, 'codex_unavailable'];
        followupRequests.finish(key, { status: 'rejected', textDigest, httpStatus, error: code });
        return json(httpStatus, { error: code, requestId });
      }
      if ('queuedSubmissionId' in result) {
        const { queuedSubmissionId } = result;
        if (!allowQueue || typeof queuedSubmissionId !== 'string' || !queuedSubmissionId) return uncertain();
        followupRequests.finish(key, { status: 'queued', textDigest, rolloutPath: session.file, queuedSubmissionId });
        return queued(queuedSubmissionId);
      }
      if (typeof result.turnId !== 'string' || !result.turnId) return uncertain();
      if (session.followupTurn(clientUserMessageId, textDigest) === result.turnId) return acceptedFromHistory(result.turnId);
      followupRequests.finish(key, { status: 'accepted', textDigest, turnId: result.turnId });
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
      const list = codex.list().map(({ modelId, modelFamily, ...summary }) => summary);
      return json(200, { sessions: list });
    }
    const v2 = v2Session.exec(url.pathname);
    if (v2) {
      const [, toolId, project, session, subroute, attachment] = v2;
      const entry = sources.get(toolId);
      if (!entry?.allowed.has(project)) return json(404, { error: 'not_found' });
      const { source } = entry;
      if (source.status !== 'ready') return unavailable(source.status);
      if (subroute === 'activity') {
        const activity = await source.activity(project, session);
        if (!accepts()) return json(401, { error: 'unauthorized' });
        return activity ? json(200, activity) : json(404, { error: 'not_found' });
      }
      if (subroute === 'directory') {
        const before = url.searchParams.get('before');
        if (before !== null && !/^\d{1,8}$/.test(before)) return json(400, { error: 'invalid_cursor' });
        const cursor = before === null ? undefined : Number(before);
        const directory = await source.directory(project, session, cursor);
        if (!accepts()) return json(401, { error: 'unauthorized' });
        return directory ? json(200, directory) : json(404, { error: 'not_found' });
      }
      if (attachment) {
        if (imageRequests >= 4) return json(503, { error: 'image_busy' });
        imageRequests++;
        try {
          const image = await source.attachment(project, session, attachment, url.searchParams.get('size') === 'original');
          if (!accepts()) return json(401, { error: 'unauthorized' });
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
        const turns = detail.turns.map(({ modelId, modelFamily, ...turn }) => turn);
        return json(200, { ...detail, turns });
      }
    }
    return json(404, { error: 'not_found' });
  };

  const handle = async (req: IncomingMessage, res: ServerResponse, remote: boolean, local: boolean) => {
    const target = req.url ?? '/';
    if (remote) {
      if (req.method === 'GET') {
        if (req.headers['transfer-encoding'] || (req.headers['content-length'] ?? '0') !== '0') {
          return send(res, 400, { error: 'invalid_request' });
        }
        const route = target.split('?', 1)[0];
        if (!remoteReads.has(route) && !v1Session.test(route) && !v2Session.test(route)) {
          return send(res, 404, { error: 'not_found' });
        }
      } else {
        const pairing = req.method === 'POST' && target === remotePair;
        const writing = req.method === 'POST' && v2Followup.exec(target)?.[1] === 'codex';
        if (!pairing && !writing) return send(res, 405, { error: 'iroh_read_only' });
        if (req.headers.expect) return send(res, 417, { error: 'invalid_request' });
        if (pairing) return completePairing(req, res, 'remote');
      }
    }
    const url = new URL(target, usbUrl);
    if (url.pathname === remotePair) return send(res, 404, { error: 'not_found' });
    if (req.method === 'POST' && (url.pathname === '/v1/pair' || url.pathname === '/v2/pair')) {
      return completePairing(req, res, 'local', url.pathname === '/v1/pair', local);
    }
    const accepts = () => identity.accepts(req.headers.authorization);
    if (!accepts()) return send(res, 401, { error: 'unauthorized' });
    if (req.method === 'POST' && url.pathname === '/v2/device/unbind') {
      identity.unbind(req.headers.authorization);
      return send(res, 200, { revoked: true });
    }
    if (req.method === 'POST' && url.pathname === followupAuthorization) {
      if (!local) return send(res, 403, { error: 'local_connection_required' });
      if (!codex?.allowed.size) return send(res, 404, { error: 'not_found' });
      const body = await followupBody(req, 1024);
      if (!accepts()) return send(res, 401, { error: 'unauthorized' });
      if (!body || Object.keys(body).length !== 1 || typeof body.code !== 'string' || !/^\d{6}$/.test(body.code) ||
          !identity.authorizeFollowup(req.headers.authorization, body.code)) {
        return send(res, 403, { error: 'invalid_or_expired_followup_code' });
      }
      return send(res, 200, { authorized: true, device: device(req.headers.authorization, local) });
    }
    const write = req.method === 'POST' ? v2Followup.exec(url.pathname) : null;
    if (write) {
      if (!local && !remote) return send(res, 403, { error: 'local_connection_required' });
      // Only a scoped, authenticated phone can wait for a complete text sample.
      // Other Iroh requests retain the listener's short idle timeout.
      const grant = identity.followupGrant(req.headers.authorization, remote);
      if (grant?.permission === 'text') res.setTimeout(150_000);
      const response = await followup(req, write[1], write[2], write[3], remote);
      if (!accepts()) return send(res, 401, { error: 'unauthorized' });
      if (grant && identity.followupGrant(req.headers.authorization, remote) !== grant) {
        return send(res, 403, { error: 'followup_not_authorized' });
      }
      return send(res, response.status, response.data);
    }
    if (req.method !== 'GET') return send(res, 405, { error: 'method_not_allowed' });
    const response = await read(url, accepts, () => device(req.headers.authorization, local, remote));
    if ('image' in response) {
      const { buffer, type } = response.image;
      res.writeHead(response.status, { 'Content-Type': type, 'Content-Length': buffer.length,
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
      return res.end(buffer);
    }
    return send(res, response.status, response.data);
  };

  const servers: Server[] = [];
  async function listen(address: string, listenPort: number, remote = false) {
    const request = (req: IncomingMessage, res: ServerResponse) => {
      const peer = req.socket.remoteAddress;
      const local = !remote && !!peer && (address === '127.0.0.1' ? peer === address : lanSubnet.check(peer, 'ipv4'));
      void handle(req, res, remote, local).catch((error) => {
        if (res.headersSent || res.destroyed) return res.destroy();
        if (error instanceof OpenCodeUnavailable || error instanceof DeepSeekHarnessUnavailable) return send(res, 503, { error: 'source_unavailable' });
        send(res, 500, { error: 'request_failed' });
      });
    };
    const server = createServer({ key: identity.key, cert: identity.cert, handshakeTimeout: 8000,
      headersTimeout: 8000, requestTimeout: 10000 }, request);
    if (remote) {
      server.on('checkContinue', request);
      server.maxConnections = 32;
      server.setTimeout(30000, (socket) => socket.destroy());
    }
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(listenPort, address, resolve);
    });
    servers.push(server);
    return server;
  }
  try {
    for (const address of [lan, '127.0.0.1'].filter((value): value is string => Boolean(value))) {
      await listen(address, port);
    }
  } catch (error) {
    for (const server of servers) server.close();
    throw error;
  }
  const timers = Array.from(sources.values(), ({ refresh, interval }) => {
    void refresh();
    return setInterval(() => void refresh(), interval);
  });
  const sourceNames = device().tools.map(({ name }) => name).join('、') || '无';
  console.log(`三叶窗（CloverTap）已监听 ${[lanUrl, usbUrl].filter(Boolean).join(' 和 ')}。已配置来源 ${sourceNames}。`);
  console.log(`已共享项目 ${projects.length ? projects.map((item) => item.name).join('、') : '尚未共享项目'}`);
  console.log('输入 pair 或 usb 生成本地配对码，pair-window 打开 Iroh 配对窗口，pair-remote 输出 Iroh 配对码。配对命令默认只读，附加 write 可授权追问。输入 revoke 撤销全部手机授权，quit 退出。');
  if (values.iroh) console.log('正在启动 Iroh 外网入口。USB 和局域网已可使用。');

  let pairWindow: { close(): void } | undefined;
  const closePairWindow = () => {
    const window = pairWindow;
    pairWindow = undefined;
    try { window?.close(); } catch { console.error('无法关闭 Iroh 配对窗口。'); }
  };
  const issueRemote = (scope: PairingScope) => {
    const endpoint = iroh?.endpoint;
    if (!stopping && endpoint) return identity.invite(lanUrl ?? usbUrl, endpoint, 'remote', scope);
  };
  const showPairWindow = () => {
    if (stopping) return;
    if (!values.iroh) { console.error('配对窗口需要开启 Iroh。'); return; }
    try {
      pairWindow = openRemotePairWindow({
        issue: issueRemote,
        cancel: (code) => identity.cancelInvite(code),
        snapshotPath: process.env.CLOVERTAP_PAIR_SNAPSHOT,
      });
    } catch { console.error('无法打开 Iroh 配对窗口。'); }
  };

  function invite(command: 'pair' | 'usb' | 'pair-remote', scope: PairingScope) {
    if (!interactive && !privatePipe) {
      console.log(JSON.stringify({ type: 'pairing_error', command, error: 'private_output_required' }));
      return;
    }
    const code = command === 'pair-remote' ? issueRemote(scope) :
      identity.invite(command === 'usb' ? usbUrl : lanUrl ?? usbUrl, iroh?.endpoint, 'local', scope);
    if (!code) {
      console.log(JSON.stringify({ type: 'pairing_error', command, error: 'iroh_unavailable' }));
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
  if (interactive && !values['pair-window'] && !identity.paired) invite('pair');
  const terminal = createInterface({ input: process.stdin });
  const stop = () => {
    if (stopping) return;
    stopping = true;
    closePairWindow();
    iroh?.stop();
    timers.forEach(clearInterval);
    terminal.close();
    for (const server of servers) {
      server.close();
      server.closeAllConnections();
    }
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
    if (target === '/v2/tool-status') return reply(json(200, { device: device(undefined, false, false, true) }));
    const route = target.split('?', 1)[0];
    const session = v2Session.exec(route);
    if (!desktopReads.has(route) && !session) return reply(json(404, { error: 'not_found' }));
    const url = new URL(target, usbUrl);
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
    if (/^desktop-read\s/i.test(input)) {
      void desktopRead(input.slice('desktop-read'.length).trimStart());
      return;
    }
    const privateCommand = /^(followup-pairing|revoke-phones|manage-phones)\s/i.exec(input)?.[1].toLowerCase();
    if (privateCommand) {
      if (!privatePipe || stopping || input.length > 4096) return;
      let request;
      try { request = JSON.parse(input.slice(privateCommand.length)); } catch { return; }
      const id = request?.id;
      if (typeof id !== 'string' || !id.trim() || id.length > 128 || /[\x00-\x1f\x7f]/.test(id)) return;
      const only = (...fields: string[]) => Object.keys(request).every(key => key === 'id' || fields.includes(key));
      const manage = () => {
        if (privateCommand === 'revoke-phones' && only()) {
          identity.revoke();
          closePairWindow();
          return json(200, { revoked: true });
        }
        if (privateCommand === 'followup-pairing' && only('phoneId') && typeof request.phoneId === 'string') {
          if (!codex?.allowed.size) return json(409, { error: 'followup_unavailable' });
          const code = identity.inviteFollowup(request.phoneId);
          return code ? json(200, code) : json(409, { error: 'no_paired_device' });
        }
        if (privateCommand === 'manage-phones') {
          const { op, phoneId, value } = request;
          if (op === 'list' && only('op')) return json(200, { phones: identity.phones() });
          if (op === 'rename' && only('op', 'phoneId', 'value') && identity.renamePhone(phoneId, value) ||
              op === 'permission' && only('op', 'phoneId', 'value') && identity.setPhonePermission(phoneId, value) ||
              op === 'remove' && only('op', 'phoneId') && identity.removePhone(phoneId)) {
            return json(200, { phones: identity.phones() });
          }
        }
        return json(400, { error: 'invalid_request' });
      };
      let reply;
      try { reply = manage(); } catch { reply = json(500, { error: 'request_failed' }); }
      process.stdout.write(JSON.stringify({ type: privateCommand, id, ...reply }) + "\n");
      return;
    }
    const [command, scope, extra] = input.toLowerCase().split(/\s+/);
    if (extra || scope && command !== 'pair' && command !== 'usb' && command !== 'pair-remote') return;
    switch (command) {
      case 'pair':
      case 'usb':
      case 'pair-remote':
        if (!scope || scope === 'read') invite(command, 'read');
        else if (scope === 'write' || scope === 'followup') invite(command, 'followup');
        break;
      case 'pair-window': showPairWindow(); break;
      case 'desktop-status':
        if (pipedControl) process.stdout.write(`${JSON.stringify({ type: 'desktop-status', iroh: !!iroh?.endpoint, relay: !!iroh?.endpoint?.relayUrl })}\n`);
        break;
      case 'revoke':
        try { identity.revoke(); closePairWindow(); console.log('已撤销全部手机授权。'); }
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
      const remote = await listen('127.0.0.1', 0, true);
      if (stopping) { remote.close(); return; }
      const address = remote.address();
      if (!address || typeof address === 'string') throw new Error('回环端口不可用');
      iroh = new IrohSidecar(path.resolve(state, 'iroh'), address.port, startSidecar);
      iroh.start();
    } catch {
      console.error('Iroh 回环入口启动失败。USB 和局域网仍可使用。');
    }
  }
}

if (import.meta.main ?? (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url)) {
  main().catch((error: Error) => { console.error(error.message); process.exitCode = 1; });
}
