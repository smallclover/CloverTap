import { phoneKey, lanHost } from './pairing-fixture.ts';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { request } from 'node:https';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { project } from '../projects.ts';
import { reportedModel } from '../models.ts';

const now = 1796264005000;
const sharedId = 'ses_cloverShared';
const privateId = 'ses_cloverPrivate';
const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jJZkAAAAASUVORK5CYII=';
const hostAddress = lanHost();
const main = fileURLToPath(new URL('../main.ts', import.meta.url));
const basic = `Basic ${Buffer.from('opencode:clover-test').toString('base64')}`;

async function waitFor<T>(callback: () => Promise<T | undefined>, note: string) {
  for (let i = 0; i < 100; i++) {
    const result = await callback();
    if (result !== undefined) return result;
    await delay(60);
  }
  throw new Error(note);
}

async function listen(server: ReturnType<typeof createServer>) {
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  return (server.address() as { port: number }).port;
}

async function freePort() {
  const reservation = createServer();
  const port = await listen(reservation);
  await new Promise<void>((resolve) => reservation.close(() => resolve()));
  return port;
}

function fixture(directory: string, id: string, title: string) {
  return { id, projectID: 'fixture', title, cost: 0, tokens: { input: 0, output: 0, reasoning: 0, cache: { read: 0, write: 0 } },
    time: { created: now, updated: now }, location: { directory } };
}

const user = (index: number, text = `question ${index}`) => ({ id: `msg_user_${index}`, type: 'user', time: { created: now + index * 10 }, text });
const assistant = (index: number, id: string, text = `answer ${index}`) => ({ id: `msg_assistant_${index}`, type: 'assistant',
  agent: 'build', time: { created: now + index * 10 + 1, completed: now + index * 10 + 2 }, model: { id, providerID: 'fixture' }, finish: 'stop',
  content: [{ type: 'text', text }, { type: 'reasoning', text: 'private reasoning' }] });
const idle = (index: number, outcome = 'succeeded') => ({ id: `msg_idle_${index}`, type: 'idle', outcome,
  time: { created: now + index * 10 + 3 } });

async function startClover(base: string, root: string, endpoint: string, cleanups: (() => Promise<void>)[], useWindowsLauncher = false) {
  const state = path.join(base, 'clover-state');
  const home = path.join(base, 'codex');
  const port = await freePort();
  const script = fileURLToPath(new URL('../../start-windows.ps1', import.meta.url));
  const cmd = useWindowsLauncher ? 'powershell.exe' : process.execPath;
  const args = useWindowsLauncher
    ? ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, '-Port', String(port), '-StateDirectory', state,
      '-CodexHome', home, '-ProjectRoot', root, '-OpenCodeUrl', endpoint, '-PrivateStdio', '-LanAddress', hostAddress]
    : [main, '--port', String(port), '--lan', hostAddress, '--state-dir', state, '--codex-home', home, '--project', root, '--opencode-url', endpoint, '--private-stdio'];
  const child = spawn(cmd, args,
    { env: { ...process.env, CLOVERTAP_OPENCODE_PASSWORD: 'clover-test', CLOVERTAP_OPENCODE_USERNAME: 'opencode' },
    stdio: ['pipe', 'pipe', 'pipe'], windowsHide: true });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  const output = createInterface({ input: child.stdout });
  cleanups.push(async () => {
    if (child.exitCode === null) child.stdin.end('quit\n');
    await closed;
    output.close();
  });
  let invite: {code: string; pin: string} | undefined;
  let listening = false;
  let stderr = '';
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
  output.on('line', (line) => {
    if (line.startsWith('{"v":2,')) invite = JSON.parse(line);
    else if (line.includes(`https://${hostAddress}:${port}`)) listening = true;
  });
  await waitFor(async () => {
    if (child.exitCode !== null) throw new Error(`CloverTap exited. ${stderr}`);
    return listening || undefined;
  }, 'CloverTap did not announce its HTTPS listener');
  child.stdin.write('pair\n');
  await waitFor(async () => {
    if (child.exitCode !== null) throw new Error(`CloverTap exited. ${stderr}`);
    return invite;
  }, 'CloverTap did not display an invitation');
  const cert = JSON.parse(await readFile(path.join(state, 'identity.json'), 'utf8')).cert;
  let token: string;
  const call = (route: string, { auth = true, body }: { auth?: boolean; body?: object } = {}) =>
    new Promise<{ status: number; bytes: Buffer; json: () => any }>((resolve, reject) => {
      const data = body && JSON.stringify(body);
      const headers: Record<string, string | number> = {};
      if (auth) headers.authorization = `Bearer ${token}`;
      if (data) { headers['content-type'] = 'application/json'; headers['content-length'] = Buffer.byteLength(data); }
      const req = request({ host: hostAddress, port, path: route, ca: cert, checkServerIdentity: () => undefined,
        method: data ? 'POST' : 'GET', headers }, (res) => {
        const chunks: Buffer[] = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () => {
          const bytes = Buffer.concat(chunks);
          resolve({ status: res.statusCode ?? 0, bytes, json: () => JSON.parse(bytes.toString('utf8')) });
        });
      });
      req.on('error', reject);
      req.end(data);
    });
  const pair = await call('/v2/pair', { auth: false, body: phoneKey().proof(invite) });
  assert.equal(pair.status, 200);
  token = pair.json().token;
  return call;
}

test('maps gallery IDs from actual model IDs and preserves unknown labels', () => {
  const examples = { gpt: 'openai/gpt-6.2-sol', claude: 'anthropic/claude-opus-4-7', grok: 'grok-4',
    gemini: 'gemini-3.1-pro', deepseek: 'deepseek-v4', glm: 'glm-5', kimi: 'kimi-k2.6', qwen: 'qwen3-coder',
    minimax: 'MiniMax-M2.5', mistral: 'devstral-2', llama: 'meta/Llama-4-Maverick', hunyuan: 'hunyuan-t1',
    mimo: 'MiMo-V2-Pro', seed: 'seed-2-0', doubao: 'doubao-pro-32k' };
  for (const [modelFamily, modelId] of Object.entries(examples)) assert.deepEqual(reportedModel(modelId), { modelId, modelFamily });
  assert.deepEqual(reportedModel('anthropic/new-release'), { modelId: 'anthropic/new-release' });
  assert.deepEqual(reportedModel('codex-auto-review'), { modelId: 'codex-auto-review' });
  assert.deepEqual(reportedModel(undefined), {});
});

test('routes read-only OpenCode with canonical project ownership and preserves Codex during source failure', async (t) => {
  const base = await mkdtemp(path.join(tmpdir(), 'clover-opencode-test-'));
  const cleanups: (() => Promise<void>)[] = [];
  t.after(async () => {
    for (const clean of cleanups.reverse()) await clean();
    await rm(base, { recursive: true, force: true });
  });
  const shared = path.join(base, 'shared');
  const subdirectory = path.join(shared, 'nested');
  const excluded = path.join(base, 'shared-excluded');
  const journal = path.join(base, 'codex', 'sessions');
  await Promise.all([subdirectory, excluded, journal].map((dir) => mkdir(dir, { recursive: true })));
  const link = path.join(shared, 'private-junction');
  await symlink(excluded, link, process.platform === 'win32' ? 'junction' : 'dir');
  await writeFile(path.join(journal, 'rollout-codex.jsonl'), [
    { type: 'session_meta', payload: { id: sharedId, cwd: shared, source: 'vscode' } },
    { type: 'event_msg', payload: { type: 'task_started', turn_id: 'codex-turn' } },
    { type: 'turn_context', payload: { turn_id: 'codex-turn', model: 'gpt-6.2-sol' } },
    { type: 'event_msg', payload: { type: 'agent_message', turn_id: 'codex-turn', message: 'Only Codex' } },
    { type: 'event_msg', payload: { type: 'task_complete', turn_id: 'codex-turn' } },
  ].map((row) => JSON.stringify({ timestamp: new Date(now).toISOString(), ...row })).join('\n') + '\n');
  const visible = { ...fixture(subdirectory, sharedId, 'OpenCode visible'), outcome: 'succeeded' };
  const extra = fixture(shared, 'ses_other', '');
  const privateSession = fixture(excluded, privateId, 'OpenCode PRIVATE');
  const linkSession = fixture(link, 'ses_junction', 'OpenCode JUNCTION');
  const child = { ...fixture(shared, 'ses_child', 'Private agent subtask'), parentID: sharedId };
  const first = { ...user(0), files: [{ mime: 'image/png', data: png }] };
  const messages = [first, assistant(0, 'claude-opus-4-7'), idle(0), user(1), { ...assistant(1, 'gpt-6.2-sol'), finish: 'tool-calls' }, user(2)];
  const calls: string[] = [];
  let health = '401';
  let moveAfterRead = false;
  let visibleDirectory = subdirectory;
  const upstream = createServer((req, res) => {
    const url = new URL(req.url!, 'http://127.0.0.1');
    calls.push(`${req.method} ${url.pathname}`);
    const respond = (status: number, body: unknown) => res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
    if (req.headers.authorization !== basic || health === '401') return respond(401, {});
    if (health === '503') return respond(503, {});
    const cursor = url.searchParams.get('cursor');
    const body = (data: unknown[], next: string | null = null) => ({ data, cursor: { previous: null, next } });
    const current = { ...visible, location: { directory: visibleDirectory } };
    if (url.pathname === '/api/session') return respond(200, cursor ? body([privateSession, linkSession, child]) : body([current, extra], 'list-next'));
    if (url.pathname === '/api/session/active') return respond(200, { data: {} });
    const route = /^\/api\/session\/([^/]+)(\/message)?$/.exec(url.pathname);
    if (!route) return respond(404, {});
    const [, id, history] = route;
    const entry = [current, extra, privateSession, linkSession, child].find((item) => item.id === id);
    if (!entry) return respond(404, {});
    if (!history) return respond(200, { data: entry });
    const rows = id === sharedId ? messages : [user(0), assistant(0, 'deepseek-v4', 'OTHER')];
    if (url.searchParams.get('type') === 'assistant') return respond(200, body(rows.filter((item) => item.type === 'assistant').slice(-1)));
    if (moveAfterRead) visibleDirectory = excluded;
    return respond(200, cursor ? body(rows.slice(3)) : body(rows.slice(0, 3), 'history-next'));
  });
  const upstreamPort = await listen(upstream);
  cleanups.push(() => new Promise<void>((resolve) => { upstream.closeAllConnections(); upstream.close(() => resolve()); }));
  const call = await startClover(base, shared, `http://127.0.0.1:${upstreamPort}`, cleanups);
  const list = async (status: string) => waitFor(async () => {
    const res = await call('/v2/sessions');
    if (res.status !== 200) return;
    const data = res.json();
    if (data.device.sourceStatus.opencode === status) return data;
  }, `OpenCode never reached ${status}`);
  const rootId = project(await realpath(shared)).id;
  const privateRootId = project(await realpath(excluded)).id;
  const route = `/v2/sessions/opencode/${rootId}/${sharedId}`;
  const legacyList = await list('unavailable');
  assert.deepEqual(legacyList.device.tools.map((tool: any) => tool.id), ['codex', 'opencode']);
  assert.equal((await call(route)).status, 503);
  assert.equal((await call(`${route}/activity`)).status, 503);
  health = '200';
  const healthy = await list('ready');
  assert.deepEqual(healthy.device.tools.map((tool: any) => tool.id), ['codex', 'opencode']);
  assert.equal(healthy.sessions.find((row: any) => row.id === extra.id)?.titleKind, 'untitled');
  assert.equal(healthy.sessions.find((row: any) => row.tool.id === 'opencode' && row.id === sharedId)?.titleKind, undefined);
  assert.deepEqual(healthy.sessions.map((item: any) => [item.tool.id, item.modelFamily]).sort(),
    [['codex', 'gpt'], ['opencode', 'deepseek'], ['opencode', 'gpt']]);
  assert.doesNotMatch(JSON.stringify(healthy), /PRIVATE|JUNCTION|subtask|shared-excluded/);
  const v1 = (await call('/v1/sessions')).json().sessions;
  assert.equal(v1.length, 1);
  assert.equal(v1[0].modelId, undefined);
  const v1Detail = (await call(`/v1/sessions/${sharedId}`)).bytes.toString();
  assert.match(v1Detail, /Only Codex/);
  assert.doesNotMatch(v1Detail, /modelId|modelFamily/);
  assert.match((await call(`/v2/sessions/codex/${rootId}/${sharedId}`)).bytes.toString(), /Only Codex/);

  const beforeUnauthorized = calls.length;
  assert.equal((await call(route, { auth: false })).status, 401);
  assert.equal((await call(`${route}/activity`, { auth: false })).status, 401);
  assert.equal((await call(route, { body: { text: 'never send' } })).status, 405);
  assert.equal(calls.length, beforeUnauthorized);
  assert.equal((await call(`/v2/sessions/opencode/${privateRootId}/${privateId}`)).status, 404);
  for (const id of [privateId, 'ses_junction', 'ses_child']) {
    assert.equal((await call(`/v2/sessions/opencode/${rootId}/${id}`)).status, 404);
    assert.equal((await call(`/v2/sessions/opencode/${rootId}/${id}/directory`)).status, 404);
    assert.equal((await call(`/v2/sessions/opencode/${rootId}/${id}/activity`)).status, 404);
    assert.ok(!calls.includes(`GET /api/session/${id}/message`));
  }
  const response = await call(route);
  assert.equal(response.status, 200);
  const detail = response.json();
  const beforeActivity = (await call(`${route}/activity`)).json();
  assert.deepEqual(beforeActivity, { turns: [
    { id: 'msg_user_0', order: 0, status: 'completed', updatedAt: new Date(now + 3).toISOString() },
    { id: 'msg_user_1', order: 1, status: 'lastRunning', updatedAt: new Date(now + 12).toISOString() },
    { id: 'msg_user_2', order: 2, status: 'unknown', updatedAt: new Date(now + 20).toISOString() },
  ] });
  assert.deepEqual(detail.turns.map((turn: any) => [turn.id, turn.modelId, turn.modelFamily]), [
    ['msg_user_0', 'claude-opus-4-7', 'claude'], ['msg_user_1', 'gpt-6.2-sol', 'gpt'], ['msg_user_2', undefined, undefined],
  ]);
  assert.doesNotMatch(response.bytes.toString(), /private reasoning|iVBOR/);
  const image = detail.turns[0].messages[0].content[1];
  assert.equal(image.available, true);
  assert.deepEqual((await call(`${route}/images/${image.id}?size=original`)).bytes, Buffer.from(png, 'base64'));
  assert.equal((await call(`/v2/sessions/codex/${rootId}/${sharedId}/images/${image.id}`)).status, 404);
  assert.equal((await call(`/v2/sessions/opencode/${rootId}/ses_other/images/${image.id}`)).status, 404);
  assert.deepEqual((await call(`${route}/directory`)).json().turns.map((turn: any) => turn.id),
    ['msg_user_2', 'msg_user_1', 'msg_user_0']);
  assert.equal((await call(`${route}?around=msg_user_1`)).json().turns.at(-1).id, 'msg_user_1');
  messages.push(assistant(2, 'vendor/unknown-model'));
  visible.time.updated++;
  const delta = (await call(`${route}?after=${detail.epoch}.${detail.revision}`)).json();
  assert.equal(delta.reset, false);
  assert.equal(delta.turns[0].modelId, 'vendor/unknown-model');
  assert.equal(delta.turns[0].modelFamily, undefined);
  assert.equal((await call(`${route}/activity`)).json().turns.at(-1).status, 'lastRunning');
  messages.push(idle(2), user(3), assistant(3, 'gpt-6.2-sol'), idle(3, 'interrupted'), user(4), idle(4, 'failed'));
  const afterActivity = (await call(`${route}/activity`)).json();
  assert.deepEqual(afterActivity.turns.slice(-3).map((turn: any) => [turn.id, turn.order, turn.status]), [
    ['msg_user_2', 2, 'completed'], ['msg_user_3', 3, 'interrupted'], ['msg_user_4', 4, 'failed'],
  ]);
  assert.deepEqual((await call(`${route}/activity`)).json(), afterActivity);

  moveAfterRead = true;
  const moved = await call(`${route}/activity`);
  assert.equal(moved.status, 404);
  assert.equal((await call(`${route}/images/${image.id}?size=original`)).status, 404);
  moveAfterRead = false;
  visibleDirectory = subdirectory;
  health = '503';
  const degraded = await list('unavailable');
  assert.deepEqual(degraded.sessions.map((item: any) => item.tool.id), ['codex']);
  health = '200';
  assert.equal((await list('ready')).sessions.length, 3);
  assert.ok(calls.every((item) => item.startsWith('GET ')));

  await mkdir(path.join(base, 'codex', 'session_index.jsonl'));
  const withoutCodex = await waitFor(async () => {
    const response = await call('/v2/sessions');
    const data = response.json();
    if (response.status === 200 && data.device.sourceStatus.codex === 'unavailable') return data;
  }, 'Codex did not report the source error');
  assert.deepEqual(withoutCodex.device.tools.map((tool: any) => tool.id), ['codex', 'opencode']);
  assert.deepEqual(new Set(withoutCodex.sessions.map((item: any) => item.tool.id)), new Set(['opencode']));
  assert.equal((await call('/v1/sessions')).status, 503);
  assert.equal((await call(route)).status, 200);
});

test('reads imported transcripts from an isolated native OpenCode installation', {
  skip: !process.env.CLOVERTAP_TEST_OPENCODE_EXE,
}, async (t) => {
  const base = await mkdtemp(path.join(tmpdir(), 'clover-opencode-live-'));
  const cleanups: (() => Promise<void>)[] = [];
  t.after(async () => {
    for (const clean of cleanups.reverse()) await clean();
    await rm(base, { recursive: true, force: true });
  });
  const shared = path.join(base, 'shared');
  const excluded = path.join(base, 'excluded');
  await Promise.all([shared, excluded].map((dir) => mkdir(dir)));
  const port = await freePort();
  const endpoint = `http://127.0.0.1:${port}`;
  const child = spawn(process.env.CLOVERTAP_TEST_OPENCODE_EXE!, ['serve', '--port', String(port), '--hostname', '127.0.0.1'], {
    cwd: shared, windowsHide: true, stdio: ['ignore', 'ignore', 'pipe'],
    env: { ...process.env, XDG_DATA_HOME: path.join(base, 'data'), XDG_STATE_HOME: path.join(base, 'state'),
      XDG_CONFIG_HOME: path.join(base, 'config'), XDG_CACHE_HOME: path.join(base, 'cache'),
      OPENCODE_DB: path.join(base, 'opencode.db'), OPENCODE_DISABLE_AUTOUPDATE: 'true',
      OPENCODE_SERVER_USERNAME: 'opencode', OPENCODE_SERVER_PASSWORD: 'clover-test' },
  });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  let failure: Error | undefined;
  let stderr = '';
  child.on('error', (error) => { failure = error; });
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
  cleanups.push(async () => { if (child.exitCode === null) child.kill(); await closed; });
  const headers = { authorization: basic, 'content-type': 'application/json' };
  const api = (route: string, body?: object) => fetch(endpoint + route, {
    method: body ? 'POST' : 'GET', headers, body: body && JSON.stringify(body), signal: AbortSignal.timeout(3000),
  });
  await waitFor(async () => {
    if (failure) throw failure;
    if (child.exitCode !== null) throw new Error(`OpenCode exited. ${stderr}`);
    const result = await api('/api/session').catch(() => undefined);
    if (result?.ok) return result.json();
  }, 'Native OpenCode did not open its session API');
  assert.equal((await fetch(`${endpoint}/api/session`, { signal: AbortSignal.timeout(3000) })).status, 401);
  async function seed(directory: string, id: string, title: string, messages: unknown[]) {
    const create = await api('/api/experimental/session/import', { info: fixture(directory, id, title), messages, location: { directory } });
    const body = await create.text();
    assert.equal(create.status, 200, body);
    return JSON.parse(body).data.id as string;
  }
  const chronological = (messages: ReturnType<typeof user | typeof assistant | typeof idle>[]) => messages.map((message) => ({
    ...message, id: `msg_${message.time.created.toString(16).padStart(12, '0')}isolation`,
  }));
  const visibleId = await seed(shared, sharedId, 'Native OpenCode shared', chronological([
    user(0), assistant(0, 'claude-opus-4-7'), idle(0), user(1), assistant(1, 'gpt-6.2-sol'), idle(1),
  ]));
  const hiddenId = await seed(excluded, privateId, 'Native OpenCode private', chronological([user(2), assistant(2, 'grok-4', 'PRIVATE')]));
  const sourceHistory = await (await api(`/api/session/${visibleId}/message?order=asc&limit=30`)).json();
  if (sourceHistory.data?.length !== 6) {
    const spec = await (await api('/openapi.json')).json();
    assert.fail(JSON.stringify({ sourceHistory, assistantSchema: spec.components.schemas['Session.Message.Assistant'] }));
  }
  const sourceModel = await (await api(`/api/session/${visibleId}/message?order=desc&limit=1&type=assistant`)).json();
  assert.equal(sourceModel.data?.[0]?.model?.id, 'gpt-6.2-sol', JSON.stringify(sourceModel));
  const call = await startClover(base, shared, endpoint, cleanups, process.platform === 'win32');
  const data = await waitFor(async () => {
    const response = await call('/v2/sessions');
    const body = response.json();
    if (response.status === 200 && body.device.sourceStatus.opencode === 'ready') return body;
  }, 'CloverTap did not expose the native OpenCode source');
  assert.deepEqual(data.device.tools.map((tool: any) => tool.id), ['codex', 'opencode']);
  assert.equal(data.device.sourceStatus.codex, 'empty');
  assert.deepEqual(data.sessions.map((session: any) => [session.id, session.modelId, session.modelFamily]), [[visibleId, 'gpt-6.2-sol', 'gpt']]);
  const projectId = project(await realpath(shared)).id;
  assert.equal((await call(`/v2/sessions/opencode/${projectId}/${hiddenId}`)).status, 404);
  const detail = await call(`/v2/sessions/opencode/${projectId}/${visibleId}`);
  assert.equal(detail.status, 200);
  assert.deepEqual(detail.json().turns.map((turn: any) => [turn.modelFamily, turn.messages.at(-1).text]), [['claude', 'answer 0'], ['gpt', 'answer 1']]);
  assert.deepEqual((await call(`/v2/sessions/opencode/${projectId}/${visibleId}/activity`)).json().turns
    .map(({ order, status }: any) => [order, status]), [[0, 'completed'], [1, 'completed']]);
});
