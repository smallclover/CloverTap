import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { appendFile, mkdir, mkdtemp, readFile, realpath, rm, truncate, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { request } from 'node:https';
import { createServer as createHttpServer } from 'node:http';
import { createInterface } from 'node:readline';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';
import { discoverProjects, project, selectProjects } from '../projects.ts';
import { isClipboardImage } from '../images.ts';
import { Identity } from '../identity.ts';
import { phoneKey, lanHost } from './pairing-fixture.ts';

const hostAddress = lanHost();
const at = '2026-12-02T10:00:00Z';
const row = (type: string, payload: object) => JSON.stringify({ timestamp: at, type, payload }) + '\n';
const event = (type: string, turn_id: string, fields = {}) => row('event_msg', { type, turn_id, ...fields });
const user = (turn: string, id: string, content: object[]) =>
  event('item_completed', turn, { item: { type: 'UserMessage', id, content } });

test('Codex clipboard references are restricted to their documented filename shape and direct temp directory', () => {
  const scratch = path.join(tmpdir(), 'synthetic-clip-root');
  const name = 'codex-clipboard-58e6653a-def1-4ba8-8091-123456789abc.png';
  assert.equal(isClipboardImage(path.join(scratch, name), [scratch]), true);
  assert.equal(isClipboardImage(path.join(scratch, 'other.png'), [scratch]), false);
  assert.equal(isClipboardImage(path.join(scratch, 'nested', name), [scratch]), false);
});

async function port(): Promise<number> {
  const probe = createServer();
  await new Promise<void>((resolve, reject) => probe.once('error', reject).listen(0, '127.0.0.1', resolve));
  const address = probe.address();
  await new Promise<void>((resolve) => probe.close(() => resolve()));
  if (typeof address !== 'object' || !address) throw new Error('missing HTTP port');
  return address.port;
}

test('shares chosen projects, keeps v1 authorization, and scopes ordered images and 50-turn history', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clovertap-test-'));
  const state = path.join(temp, 'state');
  const home = path.join(temp, 'codex');
  const journal = path.join(home, 'sessions');
  const a = path.join(temp, 'first', 'Project');
  const b = path.join(temp, 'second', 'Project');
  const privateRoot = path.join(temp, 'private');
  await Promise.all([journal, a, b, privateRoot].map((folder) => mkdir(folder, { recursive: true })));
  const png = await sharp({ create: { width: 800, height: 500, channels: 3, background: '#68a781' } }).png().toBuffer();
  const encoded = `data:image/png;base64,${png.toString('base64')}`;
  const local = path.join(a, 'local.png');
  const outside = path.join(privateRoot, 'outside.png');
  const huge = path.join(a, 'huge.png');
  await Promise.all([writeFile(local, png), writeFile(outside, png), writeFile(huge, png)]);
  await truncate(huge, 24 * 1024 * 1024 + 1);
  const image = { type: 'image', image_url: encoded };
  const mixed = user('t-48', 'mixed', [{ type: 'text', text: '之前' }, image, { type: 'text', text: '中间' },
    { type: 'local_image', path: local }, { type: 'text', text: '之后' }]);
  const preview = '先读说明\n\n\uE200visualize\uE202{"path":"C:/Desktop/preview.html"}\uE201';
  const meta = (cwd: string, id = 'same') => row('session_meta', { id, cwd, source: 'vscode' });
  let turns = '';
  for (let i = 0; i < 50; i++) {
    const id = `t-${i}`;
    turns += event('task_started', id);
    if (i === 3) turns += event('user_message', id, { images: [encoded] });
    else if (i === 48) turns += mixed + mixed;
    else if (i === 49) turns += user(id, 'image-only', [image, { type: 'local_image', path: outside },
      { type: 'local_image', path: path.join(a, 'missing.png') }, { type: 'local_image', path: huge }]);
    else turns += user(id, `u-${i}`, [{ type: 'text', text: `Question ${i}` }]);
    if (i === 49) turns += event('item_completed', id, { item: { id: 'preview', type: 'AgentMessage',
      phase: 'final_answer', content: [{ type: 'Text', text: preview }] } });
    turns += event('task_complete', id);
  }
  await Promise.all([
    writeFile(path.join(journal, 'rollout-first.jsonl'), meta(a) + turns),
    writeFile(path.join(journal, 'rollout-second.jsonl'), meta(b) + user('b', 'b', [{ type: 'text', text: 'Second project' }])),
    writeFile(path.join(journal, 'rollout-private.jsonl'), meta(privateRoot, 'private')),
  ]);
  const discovered = await discoverProjects(home, []);
  const selected = await Promise.all([realpath(a), realpath(b)]);
  assert.deepEqual(new Set(discovered), new Set([...selected, await realpath(privateRoot)]));
  assert.deepEqual(new Set(await selectProjects(home, state, [a, b], false)), new Set(selected));
  assert.deepEqual(new Set(await selectProjects(home, state, undefined, false)), new Set(selected));

  const httpPort = await port();
  const child = spawn(process.execPath, [fileURLToPath(new URL('../main.ts', import.meta.url)), '--port', String(httpPort),
    '--codex-home', home, '--lan', hostAddress, '--state-dir', state, '--private-stdio'], { stdio: ['pipe', 'pipe', 'pipe'], windowsHide: true });
  const lines = createInterface({ input: child.stdout });
  t.after(async () => {
    lines.close();
    if (child.exitCode === null) {
      const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
      child.stdin.end('quit\n');
      await closed;
    }
    await rm(temp, { recursive: true, force: true });
  });
  let stderr = '';
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
  const invites: { code: string; pin: string }[] = [];
  const phone = phoneKey();
  lines.on('line', (line) => { if (line.startsWith('{"v":2,')) invites.push(JSON.parse(line)); });
  async function nextInvite() {
    for (let i = 0; i < 120; i++) {
      const first = invites.shift();
      if (first) return first;
      if (child.exitCode !== null) break;
      await delay(75);
    }
    throw new Error(`No pairing invitation. ${stderr}`);
  }
  child.stdin.write('pair\n');
  const first = await nextInvite();
  const cert = JSON.parse(await readFile(path.join(state, 'identity.json'), 'utf8')).cert;
  const call = (route: string, token?: string, body?: object) => new Promise<{ status: number; type?: string; bytes: Buffer; json: () => any }>((resolve, reject) => {
    const text = body === undefined ? undefined : JSON.stringify(body);
    const headers: Record<string, string | number> = {};
    if (token) headers.authorization = `Bearer ${token}`;
    if (text) { headers['content-type'] = 'application/json'; headers['content-length'] = Buffer.byteLength(text); }
    const req = request({ host: hostAddress, port: httpPort, path: route, ca: cert, checkServerIdentity: () => undefined,
      method: text === undefined ? 'GET' : 'POST', headers }, (res) => {
      const chunks: Buffer[] = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => {
        const bytes = Buffer.concat(chunks);
        resolve({ status: res.statusCode ?? 0, type: res.headers['content-type'], bytes, json: () => JSON.parse(bytes.toString('utf8')) });
      });
    });
    req.on('error', reject);
    req.end(text);
  });

  assert.equal((await call('/v1/pair', undefined, phone.proof(first))).status, 404);
  const old = await call('/v2/pair', undefined, phone.proof(first));
  assert.equal(old.status, 200);
  const token = old.json().token;
  let list = await call('/v2/sessions', token);
  for (let tries = 0; (list.status === 503 || list.json().device?.sourceStatus.codex === 'indexing') && tries < 12; tries++) {
    await delay(100);
    list = await call('/v2/sessions', token);
  }
  assert.equal(list.status, 200);
  const projectId = project(await realpath(a)).id;
  const other = project(await realpath(b)).id;
  const { sessions, device } = list.json();
  assert.ok(device.name);
  assert.deepEqual(device.tools, [{ id: 'codex', name: 'Codex',
    capabilities: { history: true, images: true, activity: true, completion: true, followup: true, codexTaskFollowup: true, codexInteractive: true, codexAutomaticFollowup: true } }]);
  assert.deepEqual(new Set(device.projects.map((item: any) => item.parent)), new Set(['first', 'second']));
  assert.deepEqual(new Set(sessions.map((item: any) => item.projectId)), new Set([projectId, other]));
  const route = `/v2/sessions/codex/${projectId}/same`;
  const otherRoute = `/v2/sessions/codex/${other}/same`;
  assert.equal((await call(`${route}/activity`)).status, 401);
  assert.equal((await call(`/v2/sessions/codex/${project(await realpath(privateRoot)).id}/private/activity`, token)).status, 404);
  const beforeActivity = (await call(`${route}/activity`, token)).json();
  assert.equal(beforeActivity.turns.length, 50);
  assert.deepEqual(beforeActivity.turns.at(-1), { id: 't-49', order: 49, status: 'completed', updatedAt: '2026-12-02T10:00:00.000Z' });
  assert.equal((await call(otherRoute, token)).json().turns[0].messages[0].text, 'Second project');
  const detail = (await call(route, token)).json();
  assert.equal(detail.turns.length, 12);
  const pure = detail.turns.at(-1).messages[0];
  assert.equal(pure.text, '');
  assert.equal(pure.content.length, 4);
  assert.deepEqual(detail.turns.at(-1).messages[1], {
    id: 'preview', role: 'assistant', phase: 'final', text: '先读说明\n\n请在电脑端查看此预览。', desktopPreviewOffsets: [6],
  });
  const notification = await call(`${route}?around=t-49`, token);
  assert.equal(notification.status, 200);
  assert.deepEqual(notification.json().turns.at(-1), detail.turns.at(-1));
  assert.doesNotMatch(notification.bytes.toString(), /visualize|preview\.html/);
  const mixedItems = detail.turns.at(-2).messages;
  assert.equal(mixedItems.length, 1);
  assert.deepEqual(mixedItems[0].content.map((part: any) => part.type === 'text' ? part.text : part.type), ['之前', 'image', '中间', 'image', '之后']);
  assert.doesNotMatch(JSON.stringify(detail), /data:image|outside\.png|local\.png/);
  const imageRoute = `${route}/images/${pure.content[0].id}`;
  assert.equal((await call(imageRoute)).status, 401);
  assert.equal((await call(`${otherRoute}/images/${pure.content[0].id}`, token)).status, 404);
  const thumb = await call(imageRoute, token);
  assert.equal(thumb.type, 'image/webp');
  assert.equal((await sharp(thumb.bytes).metadata()).width, 384);
  assert.deepEqual((await call(`${imageRoute}?size=original`, token)).bytes, png);
  assert.equal((await call(`${route}/images/${mixedItems[0].content[3].id}`, token)).status, 200);
  for (const part of pure.content.slice(1)) assert.equal((await call(`${route}/images/${part.id}`, token)).status, 404);
  const firstPage = (await call(`${route}/directory`, token)).json();
  assert.deepEqual(firstPage.turns[0], { id: 't-49', order: 49, images: 4 });
  assert.equal(firstPage.next, 25);
  const olderPage = (await call(`${route}/directory?before=25`, token)).json();
  assert.equal(olderPage.turns.length, 25);
  assert.equal(olderPage.next, null);
  const legacy = (await call(`${route}?around=t-3`, token)).json().turns.at(-1).messages[0].content[0];
  assert.equal((await call(`${route}/images/${legacy.id}`, token)).status, 200);

  const more = event('task_started', 't-50') + event('task_complete', 't-50') +
    event('task_started', 't-51') + event('task_complete', 't-51') + event('task_complete', 't-51') +
    event('task_started', 't-52') + event('agent_message', 't-52', { phase: 'final_answer', message: 'Step without completion' });
  await appendFile(path.join(journal, 'rollout-first.jsonl'), more);
  let afterActivity;
  for (let tries = 0; tries < 20; tries++) {
    afterActivity = (await call(`${route}/activity`, token)).json();
    if (afterActivity.turns?.at(-1)?.id === 't-52') break;
    await delay(100);
  }
  assert.equal(afterActivity.turns.length, 50);
  assert.equal(afterActivity.turns[0].order, 3);
  const beforeIds = new Set(beforeActivity.turns.map((turn: any) => turn.id));
  assert.deepEqual(afterActivity.turns.filter((turn: any) => !beforeIds.has(turn.id) && turn.status === 'completed')
    .map((turn: any) => turn.id), ['t-50', 't-51']);
  assert.equal(afterActivity.turns.at(-1).status, 'lastRunning');
  assert.doesNotMatch(JSON.stringify(afterActivity), /Step without|messages|title|content/);
  assert.deepEqual((await call(`${route}/activity`, token)).json(), afterActivity);
  assert.equal((await call('/v2/device/unbind', token, {})).status, 200);
  assert.equal((await call('/v1/sessions', token)).status, 401);
  child.stdin.write('pair\n');
  const newCode = await nextInvite();
  const pair = await call('/v2/pair', undefined, phone.proof(newCode));
  assert.equal(pair.status, 200);
  assert.equal((await call('/v2/device', pair.json().token)).status, 200);
  child.stdin.write('revoke\n');
  for (let i = 0; i < 12; i++) {
    if ((await call('/v2/device', pair.json().token)).status === 403) return;
    await delay(50);
  }
  assert.fail('computer revocation did not take effect');
});

test('applies tool and project changes with the original pairing and scopes desktop reads like HTTPS', { timeout: 16000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-tools-'));
  const state = path.join(temp, 'state');
  const home = path.join(temp, 'codex');
  const journal = path.join(home, 'sessions');
  const shared = path.join(temp, 'shared');
  const unshared = path.join(temp, 'unshared');
  await Promise.all([mkdir(journal, { recursive: true }), mkdir(shared), mkdir(unshared)]);
  const identity = new Identity(state);
  const token = identity.pair(phoneKey().proof(JSON.parse(identity.invite(['https://192.168.1.20:47831']))), 'lan')!;
  const phone = await readFile(path.join(state, 'phone.json'), 'utf8');
  const projectId = project(await realpath(shared)).id;
  const otherId = project(await realpath(unshared)).id;
  const codexRoute = `/v2/sessions/codex/${projectId}/MixedCase`;
  const openCodeRoute = `/v2/sessions/opencode/${projectId}/ses_Tool`;
  const sharedImage = path.join(shared, 'shared.png');
  const privateImage = path.join(unshared, 'private.png');
  const pixels = await sharp({ create: { width: 720, height: 480, channels: 3, background: '#358674' } }).png().toBuffer();
  await Promise.all([writeFile(sharedImage, pixels), writeFile(privateImage, pixels)]);
  await writeFile(path.join(journal, 'rollout-shared.jsonl'), row('session_meta', { id: 'MixedCase', cwd: shared, source: 'vscode' }) +
    event('task_started', 'Turn-A') + row('turn_context', { turn_id: 'Turn-A', model: 'gpt-5' }) + user('Turn-A', 'question', [{ type: 'text', text: 'Shared desktop text' },
      { type: 'local_image', path: sharedImage }, { type: 'local_image', path: privateImage }]) + event('task_complete', 'Turn-A'));
  await writeFile(path.join(state, 'projects.json'), JSON.stringify({ roots: [shared] }));

  let openCodeCalls = 0;
  const source = { id: 'ses_Tool', location: { directory: shared }, title: 'Configured OpenCode', time: { updated: 1000 } };
  const sourceHistory = [{ id: 'msg_User', type: 'user', time: { created: 1000 }, text: 'OpenCode desktop image',
    files: [{ mime: 'image/png', data: pixels.toString('base64') }] }];
  const upstream = createHttpServer((req, res) => {
    openCodeCalls++;
    const route = (req.url ?? '').split('?', 1)[0];
    const data = route === '/api/session' ? { data: [source], cursor: {} } : route === '/api/session/active' ? { data: {} } :
      route === '/api/session/ses_Tool' ? { data: source } : route === '/api/session/ses_Tool/message' ? { data: sourceHistory, cursor: {} } : {};
    res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(data));
  });
  await new Promise<void>((resolve, reject) => upstream.once('error', reject).listen(0, '127.0.0.1', resolve));
  const endpoint = `http://127.0.0.1:${(upstream.address() as { port: number }).port}`;
  let stop: (() => Promise<void>) | undefined;
  t.after(async () => {
    await stop?.();
    upstream.closeAllConnections();
    await new Promise<void>((resolve) => upstream.close(() => resolve()));
    await rm(temp, { recursive: true, force: true });
  });

  async function start(tools: object[], compatibilityUrl = endpoint) {
    await stop?.();
    await writeFile(path.join(state, 'tools.json'), JSON.stringify({ version: 1, tools }));
    const localPort = await port();
    const child = spawn(process.execPath, [fileURLToPath(new URL('../main.ts', import.meta.url)), '--port', String(localPort),
      '--codex-home', home, '--lan', hostAddress, '--state-dir', state, '--opencode-url', compatibilityUrl, '--private-stdio'],
    { windowsHide: true, stdio: 'pipe', env: { ...process.env, CLOVERTAP_OPENCODE_PASSWORD: 'fixture_secret' } });
    const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
    const lines = createInterface({ input: child.stdout });
    let stderr = '';
    child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
    const pending = new Map<string, (reply: any) => void>();
    const listening = new Promise<void>((resolve, reject) => {
      child.once('close', () => reject(new Error(stderr || 'Service exited before listening')));
      lines.on('line', (line) => {
        if (line.includes('已启动')) resolve();
        if (!line.startsWith('{"type":"desktop-read",')) return;
        const reply = JSON.parse(line);
        pending.get(reply.id)?.(reply);
      });
    });
    stop = async () => {
      if (child.exitCode === null) child.stdin.end('quit\n');
      await closed;
      lines.close();
    };
    await listening;
    let next = 0;
    const desktop = (route: string, extra = {}) => new Promise<any>((resolve, reject) => {
      const id = `Request-${++next}`;
      const timeout = setTimeout(() => { pending.delete(id); reject(new Error('Missing desktop-read response')); }, 4000);
      pending.set(id, (reply) => { clearTimeout(timeout); pending.delete(id); resolve(reply); });
      child.stdin.write(`desktop-read ${JSON.stringify({ id, path: route, ...extra })}\n`);
    });
    const https = (route: string) => new Promise<any>((resolve, reject) => {
      const req = request({ host: hostAddress, port: localPort, path: route, ca: identity.cert, checkServerIdentity: () => undefined,
        agent: false, headers: { Authorization: `Bearer ${token}` } }, (res) => {
        const chunks: Buffer[] = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () => resolve({ status: res.statusCode, data: JSON.parse(Buffer.concat(chunks).toString('utf8')) }));
      });
      req.once('error', reject).end();
    });
    return { desktop, https };
  }
  async function waitForSource(call: Awaited<ReturnType<typeof start>>, tool: string, status: string) {
    for (let attempt = 0; attempt < 50; attempt++) {
      const { data } = await call.desktop('/v2/sessions');
      if (data.device.sourceStatus[tool] === status) return data;
      await delay(60);
    }
    throw new Error(`Missing source status ${tool}: ${status}`);
  }

  const initial = await start([{ id: 'codex', enabled: true }, { id: 'opencode', enabled: false, url: endpoint }]);
  const list = await waitForSource(initial, 'codex', 'ready');
  assert.deepEqual(list.device.tools.map(({ id }: any) => id), ['codex']);
  assert.deepEqual(list.sessions.map(({ id }: any) => id), ['MixedCase']);
  assert.equal((await initial.https('/v2/device')).data.device.toolModels.codex.modelId, 'gpt-5');
  assert.equal(openCodeCalls, 0);
  const desktopDetail = await initial.desktop(codexRoute);
  assert.equal(desktopDetail.type, 'desktop-read');
  assert.match(desktopDetail.id, /^Request-\d+$/);
  assert.equal(desktopDetail.status, 200);
  assert.equal(desktopDetail.data.turns[0].messages[0].text, 'Shared desktop text');
  const [, sharedAttachment, privateAttachment] = desktopDetail.data.turns[0].messages[0].content;
  const thumbnailRoute = `${codexRoute}/images/${sharedAttachment.id}`;
  const thumbnail = await initial.desktop(`${thumbnailRoute}?size=thumb`);
  assert.equal(thumbnail.status, 200);
  assert.deepEqual(Object.keys(thumbnail.data).sort(), ['base64', 'mime']);
  assert.equal(thumbnail.data.mime, 'image/webp');
  const decoded = Buffer.from(thumbnail.data.base64, 'base64');
  assert.ok(decoded.length <= 6 * 1024 * 1024);
  const meta = await sharp(decoded).metadata();
  assert.equal(meta.format, 'webp');
  assert.equal(meta.width, 384);
  assert.deepEqual((await initial.desktop(thumbnailRoute)).data, thumbnail.data);
  const original = await initial.desktop(`${thumbnailRoute}?size=original`);
  assert.equal(original.status, 400);
  assert.deepEqual(original.data, { error: 'invalid_image_size' });
  assert.equal((await initial.desktop(`${thumbnailRoute}?size=thumb&size=original`)).status, 400);
  assert.equal((await initial.desktop(`${codexRoute}/images/${privateAttachment.id}`)).status, 404);
  assert.equal((await initial.desktop(`${codexRoute}/images/${'0'.repeat(40)}`)).status, 404);
  assert.equal((await initial.desktop(`/v2/sessions/codex/${otherId}/MixedCase/images/${sharedAttachment.id}`)).status, 404);
  const burst = await Promise.all(Array.from({ length: 6 }, () => initial.desktop(thumbnailRoute)));
  assert.ok(burst.some(({ status }) => status === 200));
  assert.ok(burst.some(({ status, data }) => status === 503 && data.error === 'image_busy'));
  assert.equal((await initial.desktop(thumbnailRoute)).status, 200);
  assert.equal((await initial.desktop(`${codexRoute}/directory`)).data.turns[0].id, 'Turn-A');
  assert.deepEqual((await initial.desktop(`${codexRoute}/activity`)).data, (await initial.https(`${codexRoute}/activity`)).data);
  assert.equal((await initial.desktop(`${endpoint}/v2/device`)).status, 404);
  assert.equal((await initial.desktop('/v2/device/unbind')).status, 404);
  assert.equal((await initial.desktop('/v2/device', { method: 'POST' })).status, 400);
  assert.equal((await initial.https(openCodeRoute)).status, 404);

  const switched = await start([{ id: 'codex', enabled: false }, { id: 'opencode', enabled: true, url: endpoint }], 'http://127.0.0.1:1');
  const openCodeList = await waitForSource(switched, 'opencode', 'ready');
  assert.deepEqual(openCodeList.device.tools.map(({ id }: any) => id), ['opencode']);
  assert.deepEqual(openCodeList.sessions.map(({ id }: any) => id), ['ses_Tool']);
  assert.doesNotMatch(JSON.stringify(openCodeList), /127\.0\.0\.1|fixture_secret|authorization/i);
  assert.equal((await switched.https('/v2/device')).status, 200);
  assert.equal((await switched.https(`${codexRoute}/activity`)).status, 404);
  assert.equal((await switched.desktop(codexRoute)).status, 404);
  assert.equal((await switched.desktop(thumbnailRoute)).status, 404);
  assert.equal((await switched.https('/v1/sessions/MixedCase')).status, 404);
  assert.deepEqual((await switched.https('/v1/sessions')).data.sessions, []);
  const openCodeDetail = await switched.desktop(openCodeRoute);
  assert.equal(openCodeDetail.status, 200);
  const openCodeAttachment = openCodeDetail.data.turns[0].messages[0].content[1];
  const openCodeThumbnailRoute = `${openCodeRoute}/images/${openCodeAttachment.id}`;
  assert.deepEqual((await switched.desktop(openCodeThumbnailRoute)).data, thumbnail.data);

  // A global project can remain shared for OpenCode after Codex is revoked for just this project.
  const byTool = await start([{ id: 'codex', enabled: true, projectIds: [] },
    { id: 'opencode', enabled: true, url: endpoint, projectIds: [projectId] }]);
  const byToolList = await waitForSource(byTool, 'opencode', 'ready');
  assert.ok(byToolList.device.projects.some(({ id }: any) => id === projectId));
  assert.deepEqual(byToolList.device.tools.find(({ id }: any) => id === 'codex').projectIds, []);
  assert.deepEqual(byToolList.sessions.map(({ id }: any) => id), ['ses_Tool']);
  assert.equal((await byTool.https('/v2/device')).data.device.toolModels.codex, undefined);
  for (const route of [codexRoute, codexRoute + '/activity', codexRoute + '/directory', thumbnailRoute]) {
    assert.equal((await byTool.https(route)).status, 404);
    assert.equal((await byTool.desktop(route)).status, 404);
  }
  assert.equal((await byTool.https('/v1/sessions/MixedCase')).status, 404);
  assert.deepEqual((await byTool.https('/v1/sessions')).data.sessions, []);
  assert.equal((await byTool.https(openCodeRoute)).status, 200);

  await writeFile(path.join(state, 'projects.json'), JSON.stringify({ roots: [unshared] }));
  const scoped = await start([{ id: 'opencode', enabled: true, url: endpoint }]);
  const empty = await waitForSource(scoped, 'opencode', 'empty');
  assert.deepEqual(empty.device.projects.map(({ id }: any) => id), [otherId]);
  assert.deepEqual(empty.device.tools.map(({ id }: any) => id), ['opencode']);
  assert.deepEqual(empty.sessions, []);
  assert.equal((await scoped.desktop('/v2/tool-status')).data.device.sourceStatus.opencode, 'empty');
  assert.equal((await scoped.https(`${openCodeRoute}/activity`)).status, 404);
  assert.equal((await scoped.desktop(openCodeRoute)).status, 404);
  assert.equal((await scoped.desktop(openCodeThumbnailRoute)).status, 404);
  const sources = ['qoder', 'workbuddy', 'antigravity'];
  const fixtures = sources.map(id => ({ id, enabled: true, home: path.join(temp, id),
    projectMode: 'discovered', projectIds: [projectId] }));
  for (const { id, home } of fixtures) {
    for (const [tag, cwd] of [['shared', shared], ['private', unshared]]) {
      const sessionId = 'session-' + tag;
      const file = id === 'antigravity' ? path.join(home, 'brain', sessionId, '.system_generated', 'logs', 'transcript.jsonl') :
        path.join(home, 'projects', tag, sessionId + '.jsonl');
      const model = tag === 'shared' ? 'gemini-3' : 'unshared-model';
      const question = 'synthetic request ' + tag;
      const answer = 'synthetic answer ' + tag;
      const records = id === 'antigravity' ? [
        { type: 'SESSION_METADATA', workspacePaths: [cwd] },
        { type: 'USER_INPUT', source: 'USER_EXPLICIT', created_at: at, content: question, step_index: 0 },
        { type: 'PLANNER_RESPONSE', source: 'MODEL', created_at: at, content: answer, model, status: 'DONE', step_index: 1 },
      ] : (id === 'qoder' ? [
        { type: 'runtime-config', model: tag === 'shared' ? 'auto' : model },
        { type: 'user', uuid: 'question', businessModelKey: tag === 'shared' ? 'auto' : model,
          message: { role: 'user', content: question } },
        { type: 'assistant', uuid: 'actual-answer', parentUuid: 'question',
          message: { role: 'assistant', content: answer, model, stop_reason: 'end_turn' } },
        ...(tag === 'shared' ? [
          { type: 'assistant', uuid: 'router-answer', parentUuid: 'actual-answer',
            message: { role: 'assistant', content: 'Router-only answer', model: 'Auto', stop_reason: 'end_turn' } },
          { type: 'user', uuid: 'next-question', businessModelKey: 'auto',
            message: { role: 'user', content: 'New question' } },
          { type: 'assistant', uuid: 'late-answer', parentUuid: 'actual-answer',
            message: { role: 'assistant', content: 'Late reply to earlier question', model: 'claude-sonnet', stop_reason: 'end_turn' } },
          { type: 'assistant', uuid: 'error-answer', parentUuid: 'next-question', isApiErrorMessage: true,
            message: { role: 'assistant', content: 'Synthetic error payload', model: '<synthetic>', stop_reason: 'stop_sequence' } },
        ] : []),
      ] : [
        { type: 'message', role: 'user', content: question },
        { type: 'message', role: 'assistant', content: answer, providerData: { requestModelId: 'Auto', model }, status: 'completed' },
      ]).map(record => ({ ...record, cwd, sessionId, timestamp: at }));
      await mkdir(path.dirname(file), { recursive: true });
      await writeFile(file, records.map(record => JSON.stringify(record)).join('\n') + '\n');
    }
  }
  const readers = await start(fixtures);
  for (const id of sources) await waitForSource(readers, id, 'ready');
  const snapshot = (await readers.https('/v2/sessions')).data;
  assert.equal(snapshot.sessions.length, 3);
  assert.deepEqual(snapshot.device.projects.map((p: any) => p.id), [projectId]);
  assert.doesNotMatch(JSON.stringify(snapshot), /unshared-model|synthetic request private/);
  for (const session of snapshot.sessions) {
    const id = session.tool.id;
    const base = '/v2/sessions/' + id + '/';
    const route = base + projectId + '/' + session.id;
    assert.equal(snapshot.device.tools.find((t: any) => t.id === id).capabilities.followup, undefined);
    assert.equal(snapshot.device.toolModels[id].modelId, id === 'workbuddy' ? 'Auto' : id === 'qoder' ? 'auto' : 'gemini-3');
    if (id === 'workbuddy') assert.equal(snapshot.device.toolModels[id].actualModelId, 'gemini-3');
    if (id === 'qoder') assert.equal(snapshot.device.toolModels[id].actualModelId, undefined);
    for (const reader of [readers.https, readers.desktop]) {
      const result = await reader(route);
      assert.equal(result.status, 200);
      const messages = result.data.turns[0].messages;
      assert.deepEqual(messages.map((m: any) => m.text), [
        'synthetic request shared', 'synthetic answer shared',
        ...(id === 'qoder' ? ['Router-only answer', 'Late reply to earlier question'] : []),
      ]);
      assert.equal(messages[0].actualModelId, undefined);
      assert.equal(messages[1].actualModelId, 'gemini-3');
      assert.equal(messages[1].actualModelFamily, 'gemini');
      if (id === 'qoder') {
        assert.equal(messages[2].actualModelId, undefined);
        assert.equal(messages[3].actualModelId, 'claude-sonnet');
        assert.equal(result.data.turns[1].actualModelId, undefined);
        assert.equal(result.data.turns[1].status, 'failed');
        assert.doesNotMatch(JSON.stringify(result.data), /Synthetic error payload|<synthetic>/);
      }
      assert.equal((await reader(base + otherId + '/' + session.id)).status, 404);
    }
  }
  const off = await start([]);
  assert.deepEqual((await off.https('/v2/device')).data.device.tools, []);
  assert.deepEqual((await off.https('/v2/sessions')).data.sessions, []);
  const bindings = (raw: string) => JSON.parse(raw).devices.map(({ id, tokenDigest, permissions }) =>
    ({ id, tokenDigest, permissions }));
  assert.ok(JSON.stringify(bindings(await readFile(path.join(state, 'phone.json'), 'utf8'))) === JSON.stringify(bindings(phone)));
});
