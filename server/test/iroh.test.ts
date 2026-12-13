import { phoneKey, lanHost } from './pairing-fixture.ts';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdir, mkdtemp, open, readFile, rm, writeFile } from 'node:fs/promises';
import { request } from 'node:https';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';
import test from 'node:test';
import sharp from 'sharp';
import { Identity } from '../identity.ts';
import { followupClientMessageId, followupRequestKey } from '../followup-requests.ts';
import { IrohSidecar, configuredRelay } from '../iroh.ts';
import { project } from '../projects.ts';

async function until<T>(check: () => Promise<T | undefined>, note: string) {
  for (let i = 0; i < 130; i++) {
    const result = await check();
    if (result !== undefined) return result;
    await delay(60);
  }
  throw new Error(note);
}

const hostAddress = lanHost();
const relayUrl = 'https://aps1-1.relay.n0.iroh.link./';
const fixtureCode = `
  import fs from 'node:fs';
  import path from 'node:path';
  import { randomBytes } from 'node:crypto';
  const [directory, port] = process.argv.slice(1);
  const key = path.join(directory, 'fixture-key');
  if (!fs.existsSync(key)) fs.writeFileSync(key, randomBytes(32).toString('hex'));
  const endpointId = fs.readFileSync(key, 'utf8');
  fs.writeFileSync(path.join(directory, 'fixture-connection.json'), JSON.stringify({ port: Number(port), pid: process.pid, endpointId }));
  const ready = JSON.stringify({ type:'ready', endpointId, relayUrl: ${JSON.stringify(relayUrl)} });
  process.stdout.write('waiting for uplink\\n' + ready.slice(0, 20));
  setTimeout(() => {
    process.stdout.write(ready.slice(20) + '\\n');
    let hasRelay = true;
    setInterval(() => {
      const available = !fs.existsSync(path.join(directory, 'fixture-no-relay'));
      if (available === hasRelay) return;
      hasRelay = available;
      process.stdout.write((hasRelay ? ready : JSON.stringify({ type: 'ready', endpointId })) + '\\n');
    }, 50);
  }, 300);
`;

const supervisorEntry = new URL('../iroh.ts', import.meta.url).href;
const fixtureSupervisor = `
    import { spawn } from 'node:child_process';
    import { superviseIroh } from ${JSON.stringify(supervisorEntry)};
    superviseIroh(() => spawn(process.execPath, ['--input-type=module', '-e', ${JSON.stringify(fixtureCode)}, '--', ...process.argv.slice(1)], {
        windowsHide: true, stdio: 'pipe',
    }));
`;

const entry = new URL('../main.ts', import.meta.url).href;
const runner = `
  import { spawn } from 'node:child_process';
  import assert from 'node:assert/strict';
  import { main } from ${JSON.stringify(entry)};
  const launch = (state, port) => spawn(process.execPath, ['--input-type=module', '-e', ${JSON.stringify(fixtureSupervisor)}, '--', state, String(port)], {
    windowsHide: true, stdio: 'pipe',
  });

  let runs = 0;
  const responses = [];
  await main(launch, async (input) => {
    assert.equal(input.nativeTask, true);
    assert.equal(input.canStart(), true);
    const turnId = 'native-iroh-' + ++runs;
    if (input.interaction) {
      const offered = input.interaction.show(turnId, {
        method: 'item/permissions/requestApproval', requestId: runs, canApprove: false,
        params: { itemId: 'permission-item', cwd: input.cwd, permissions: { network: true } },
        reply: result => responses.push(result), decline: () => responses.push('declined'),
      });
      assert.equal(offered, true);
    }
    return { turnId };
  });
`;

async function freePort(): Promise<number> {
  const reserve = createServer();
  await new Promise<void>((resolve, reject) => {
    reserve.once('error', reject);
    reserve.listen(0, '127.0.0.1', resolve);
  });
  const { port } = reserve.address() as { port: number };
  await new Promise<void>((resolve) => reserve.close(() => resolve()));
  return port;
}

test('Iroh first pairing is scoped to the dedicated TLS listener and preserves each phone authorization', { timeout: 22000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-iroh-test-'));
  const state = path.join(temp, 'state');
  const home = path.join(temp, 'codex');
  const root = path.join(temp, 'shared');
  const privateRoot = path.join(temp, 'private');
  const qoderHome = path.join(temp, 'qoder');
  const qoderPrivate = path.join(root, 'unshared-qoder');
  const journal = path.join(home, 'sessions');
  const qoderJournal = path.join(qoderHome, 'projects', 'synthetic');
  await Promise.all([root, privateRoot, journal, qoderJournal, qoderPrivate].map((directory) => mkdir(directory, { recursive: true })));
  const ident = new Identity(state);
  const oldToken = 'A'.repeat(43);
  const png = await sharp({ create: { width: 12, height: 6, channels: 3, background: '#168777' } }).png().toBuffer();
  const row = (type: string, payload: object) => JSON.stringify({ timestamp: '2026-12-03T00:00:00Z', type, payload }) + '\n';
  const doc = (cwd: string, text: string) => row('session_meta', { id: 'shared-id', cwd, source: 'vscode' }) +
    row('event_msg', { type: 'task_started', turn_id: 'turn-id' }) +
    row('event_msg', { type: 'user_message', turn_id: 'turn-id', message: text, images: [`data:image/png;base64,${png.toString('base64')}`] }) +
    row('event_msg', { type: 'task_complete', turn_id: 'turn-id' });
  await writeFile(path.join(journal, 'rollout-shared.jsonl'), doc(root, 'public fixture'));
  await writeFile(path.join(journal, 'rollout-private.jsonl'), doc(privateRoot, 'private fixture'));
  await writeFile(path.join(state, 'tools.json'), JSON.stringify({ version: 1, tools: [
    { id: 'codex', enabled: true },
    { id: 'qoder', enabled: true, home: qoderHome, projectMode: 'discovered', projectIds: [project(root).id] },
  ] }));
  const qoderLog = (sessionId: string, cwd: string, selection: string, records: object[]) =>
    writeFile(path.join(qoderJournal, sessionId + '.jsonl'), [{ type: 'runtime-config', model: selection }, ...records]
      .map(record => JSON.stringify({ sessionId, cwd, timestamp: '2026-12-03T00:00:00Z', ...record })).join('\n') + '\n');
  await qoderLog('visible-qoder', root, 'auto', [
    { type: 'user', uuid: 'q1', businessModelKey: 'auto', message: { role: 'user', content: 'Synthetic routed question' } },
    { type: 'assistant', uuid: 'a1', parentUuid: 'q1',
      message: { role: 'assistant', content: 'Synthetic confirmed reply', model: 'gemini-3' } },
    { type: 'assistant', uuid: 'a2', parentUuid: 'a1',
      message: { role: 'assistant', content: 'Synthetic unknown reply', model: 'auto' } },
    { type: 'user', uuid: 'q2', businessModelKey: 'auto', message: { role: 'user', content: 'Synthetic next question' } },
    { type: 'assistant', uuid: 'a3', parentUuid: 'q2', isApiErrorMessage: true,
      message: { role: 'assistant', content: 'Synthetic hidden error', model: '<synthetic>' } },
  ]);
  await qoderLog('excluded-qoder', qoderPrivate, 'excluded-model', [
    { type: 'user', uuid: 'private-q1', message: { role: 'user', content: 'Synthetic excluded question' } },
  ]);

  const localPort = await freePort();
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(localPort),
    '--lan', hostAddress, '--state-dir', state, '--codex-home', home, '--project', root, '--iroh', '--private-stdio'], { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  const output = createInterface({ input: child.stdout });
  let stderr = '';
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
  const invites: any[] = [];
  const errors: any[] = [];
  const desktopStatuses: any[] = [];
  const managed: any[] = [];
  const lines: string[] = [];
  output.on('line', (line) => {
    if (line.startsWith('{"v":2,')) invites.push(JSON.parse(line));
    else if (line.startsWith('{"type":"pairing_error"')) errors.push(JSON.parse(line));
    else if (line.startsWith('{"type":"desktop-status"')) desktopStatuses.push(JSON.parse(line));
    else if (line.startsWith('{"type":"manage-phones"')) managed.push(JSON.parse(line));
    else lines.push(line);
  });
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.stdin.end('quit\n');
    const force = setTimeout(() => child.kill(), 2000);
    try { await closed; } finally { clearTimeout(force); }
    output.close();
    await rm(temp, { recursive: true, force: true });
  });

  type Result = { status: number; data: Buffer; fingerprint?: string; json: () => any };
  function call(port: number, route: string, { token, body, method = body ? 'POST' : 'GET', headers = {} }:
    { token?: string; body?: object; method?: string; headers?: Record<string, string | number> } = {}): Promise<Result> {
    if (token) headers.Authorization = `Bearer ${token}`;
    const payload = body && JSON.stringify(body);
    if (payload) { headers['Content-Type'] = 'application/json'; headers['Content-Length'] = Buffer.byteLength(payload); }
    return new Promise((resolve, reject) => {
      const req = request({ host: port === localPort ? hostAddress : '127.0.0.1', port, path: route, method, headers, ca: ident.cert,
        checkServerIdentity: () => undefined, agent: false, timeout: 1500 }, (res) => {
        const peer = (res.socket as import('node:tls').TLSSocket).getPeerCertificate();
        const fingerprint = peer.fingerprint256?.replaceAll(':', '').toLowerCase();
        const chunks: Buffer[] = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () => {
          const data = Buffer.concat(chunks);
          resolve({ status: res.statusCode ?? 0, data, fingerprint, json: () => JSON.parse(data.toString('utf8')) });
        });
      });
      req.once('error', reject);
      req.once('timeout', () => req.destroy(new Error('timeout')));
      req.end(payload);
    });
  }


  await until(async () => {
    if (child.exitCode !== null) throw new Error(stderr);
    if ((await call(localPort, '/v2/device', { token: oldToken }).catch(() => undefined))?.status === 401) return true;
  }, 'The LAN listener did not reject a bad token');
  const ready = await until(async () => {
    try {
      return JSON.parse(await readFile(path.join(state, 'iroh', 'fixture-connection.json'), 'utf8')) as
        { port: number; pid: number; endpointId: string };
    } catch { return undefined; }
  }, 'Missing dedicated listener');
  const checkDesktopStatus = async (iroh: boolean, relay: boolean) => {
    child.stdin.write('desktop-status\n');
    await until(async () => {
      const status = desktopStatuses.shift();
      if (!status) child.stdin.write('desktop-status\n');
      return status?.iroh === iroh && status?.relay === relay || undefined;
    }, 'Unexpected Iroh status');
  };
  assert.notEqual(ready.port, localPort);
  await checkDesktopStatus(true, true);
  const invite = () => {
    child.stdin.write('pair\n');
    return until(async () => invites.shift(), 'Missing private invite');
  };
  const manage = async (op: string, params: Record<string, string> = {}) => {
    child.stdin.write('manage-phones ' + JSON.stringify({ id: 'fixture', op, ...params }) + '\n');
    const result = await until(async () => managed.shift(), 'Missing private management response');
    assert.equal(result.status, 200);
    return result.data.phones;
  };
  const a = phoneKey(), b = phoneKey();
  const invitation = await invite();
  assert.equal(invitation.v, 2);
  assert.equal(invitation.pairVia, undefined);
  assert.deepEqual(invitation.lanUrls, ['https://' + hostAddress + ':' + localPort]);
  assert.equal(invitation.url, invitation.lanUrls[0]);
  assert.equal(invitation.iroh.endpointId, ready.endpointId);
  const firstProof = a.proof(invitation);
  assert.equal((await call(localPort, '/v2/pair', { body: { code: invitation.code } })).status, 403);
  assert.equal((await call(localPort, '/v1/pair', { body: firstProof })).status, 404);
  const paired = await Promise.all([
    call(localPort, '/v2/pair', { body: firstProof }),
    call(ready.port, '/v2/pair', { body: firstProof }),
  ]);
  assert.deepEqual(paired.map(result => result.status), [200, 200]);
  let token = paired[0].json().token as string;
  assert.ok(token === paired[1].json().token);
  assert.equal(paired[1].json().device.accessPolicy.permission, 'read');
  assert.equal((await call(ready.port, '/v2/pair', { body: b.proof(invitation) })).status, 403);
  const secondInvite = await invite();
  const secondProof = b.proof(secondInvite);
  const second = await call(ready.port, '/v2/pair', { body: secondProof });
  const localRetry = await call(localPort, '/v2/pair', { body: secondProof });
  assert.equal(localRetry.status, 200);
  assert.ok(localRetry.json().token === second.json().token);
  assert.equal(localRetry.json().device.accessPolicy.permission, 'readWrite');
  assert.equal(second.status, 200);
  const other = second.json().token;
  const phones = await manage('list');
  assert.equal(phones.length, 2);
  assert.deepEqual(phones.map((phone: { name: string }) => phone.name), ['示例手机', '示例手机']);
  assert.deepEqual(second.json().device.accessPolicy, { channel: 'remote', permission: 'read', deviceId: b.id });
  const localDevice = paired[0].json().device;
  assert.deepEqual(localDevice.accessPolicy, { channel: 'lan', permission: 'readWrite', deviceId: a.id });
  const remoteDevice = await call(ready.port, '/v2/device', { token });
  assert.equal(remoteDevice.fingerprint, ident.fingerprint);
  assert.deepEqual(remoteDevice.json().device.iroh, { endpointId: ready.endpointId, relayUrl });
  assert.deepEqual(remoteDevice.json().device.accessPolicy, { channel: 'remote', permission: 'read', deviceId: a.id });
  assert.equal(remoteDevice.json().device.tools[0].capabilities.codexTaskFollowup, undefined);
  assert.deepEqual(remoteDevice.json().device.lanUrls, invitation.lanUrls);
  const relayOff = path.join(state, 'iroh', 'fixture-no-relay');
  await writeFile(relayOff, '');
  await checkDesktopStatus(false, false);
  const onlyLan = await invite();
  assert.deepEqual(onlyLan.lanUrls, invitation.lanUrls);
  assert.equal(onlyLan.iroh, undefined);
  await rm(relayOff);
  await checkDesktopStatus(true, true);
  assert.equal((await call(ready.port, '/v2/sessions', { token })).json().sessions.length, 2);
  assert.equal((await call(ready.port, '/v2/device/authorize-followup', { token, body: {} })).status, 405);

  const projectId = project(root).id;
  const sessionRoute = '/v2/sessions/codex/' + projectId + '/shared-id';
  const replies = sessionRoute + '/interactions';
  const followups = sessionRoute + '/followups';
  const post = { requestId: randomUUID(), text: 'Synthetic interactive request' };
  const taskHeaders = () => ({ 'X-CloverTap-Codex-Task': '1', 'X-CloverTap-Codex-Interaction': 'normal' });
  await until(async () => {
    const response = await call(localPort, sessionRoute, { token });
    return response.status === 200 || undefined;
  }, 'Synthetic Codex session unavailable');
  assert.equal((await call(ready.port, followups, { token, body: post, headers: taskHeaders() })).json().error, 'access_revoked');
  const sent = await call(localPort, followups, { token, body: post, headers: taskHeaders() });
  assert.equal(sent.status, 202);
  const receiptKey = followupRequestKey(a.id, projectId, 'shared-id', post.requestId);
  const savedReceipt = JSON.parse(await readFile(path.join(state, 'followup-requests', receiptKey + '.json'), 'utf8'));
  assert.equal(savedReceipt.status, 'accepted', stderr.includes('无法更新手机消息回执') ? 'Could not persist receipt' : 'Receipt was not accepted');
  const clientId = followupClientMessageId(receiptKey);
  assert.equal(sent.json().clientUserMessageId, clientId);
  const interaction = (await call(localPort, replies, { token })).json().pending[0];
  assert.ok(interaction?.id);
  const decline = { id: interaction.id, decision: 'decline' };
  assert.equal((await call(ready.port, replies, { token, body: decline })).json().error, 'access_revoked');
  await manage('permission', { phoneId: a.id, channel: 'remote', value: 'readWrite' });
  const qoderRoute = '/v2/sessions/qoder/' + projectId + '/visible-qoder';
  const excludedQoderRoute = '/v2/sessions/qoder/' + project(qoderPrivate).id + '/excluded-qoder';
  const compareRoutes = ['/v2/device', '/v2/sessions', qoderRoute];
  const responses = await Promise.all([localPort, ready.port].map(port =>
    Promise.all(compareRoutes.map(route => call(port, route, { token })))));
  assert.deepEqual(responses.map(side => side.map(result => result.status)), [[200, 200, 200], [200, 200, 200]]);
  const [[lanDevice, lanSessions, lanHistory], [remoteProfile, remoteSessions, remoteHistory]] =
    responses.map(side => side.map(result => result.json()));
  assert.deepEqual(lanDevice.device.accessPolicy, { channel: 'lan', permission: 'readWrite', deviceId: a.id });
  assert.deepEqual(remoteProfile.device.accessPolicy, { channel: 'remote', permission: 'readWrite', deviceId: a.id });
  assert.deepEqual(lanDevice.device.toolModels, remoteProfile.device.toolModels);
  assert.deepEqual(lanSessions.device.toolModels, remoteSessions.device.toolModels);
  assert.deepEqual(lanSessions.sessions, remoteSessions.sessions);
  assert.deepEqual(lanHistory, remoteHistory);
  assert.deepEqual(remoteProfile.device.toolModels.qoder, { modelId: 'auto', modelSource: 'selected', source: 'recent' });
  assert.deepEqual(remoteHistory.turns.map((turn: any) => [turn.modelId, turn.modelSource, turn.actualModelId,
    turn.messages.map((msg: any) => [msg.modelId, msg.actualModelId, msg.actualModelFamily, msg.modelSource])]), [
    ['auto', 'selected', undefined, [[undefined, undefined, undefined, undefined],
      ['gemini-3', 'gemini-3', 'gemini', 'reported'], [undefined, undefined, undefined, undefined]]],
    ['auto', 'selected', undefined, [[undefined, undefined, undefined, undefined]]],
  ]);
  assert.doesNotMatch(JSON.stringify(responses.map(side => side.map(result => result.json()))),
    /excluded-qoder|excluded-model|Synthetic excluded question|Synthetic hidden error|<synthetic>/);
  for (const port of [localPort, ready.port]) assert.equal((await call(port, excludedQoderRoute, { token })).status, 404);
  await manage('rename', { phoneId: a.id, value: '本机重命名' });
  assert.equal((await call(ready.port, replies, { token: other })).status, 403);
  assert.deepEqual((await call(localPort, replies, { token: other })).json(), { pending: [] });
  const rotated = await call(ready.port, '/v2/pair', { body: a.proof(await invite(), '新型号') });
  assert.equal(rotated.status, 200);
  const old = token;
  token = rotated.json().token;
  assert.equal((await call(localPort, '/v2/device', { token: old })).status, 401);
  assert.equal((await manage('list')).find((phone: { id: string }) => phone.id === a.id).name, '本机重命名');
  assert.equal((await call(ready.port, replies, { token })).json().pending[0].id, interaction.id);
  assert.equal((await call(ready.port, replies, { token, body: { ...decline, decision: 'accept' } })).status, 409);
  assert.deepEqual((await call(ready.port, replies, { token, body: decline })).json(), { status: 'submitted' });
  assert.deepEqual((await call(ready.port, replies, { token, body: decline })).json(), { status: 'submitted' });
  assert.deepEqual((await call(ready.port, followups, { token, body: post, headers: taskHeaders() })).json(), sent.json());

  const next = { ...post, requestId: randomUUID() };
  const nextResult = await call(ready.port, followups, { token, body: next, headers: taskHeaders() });
  assert.equal(nextResult.json().turnId, 'native-iroh-2');
  const pending = (await call(ready.port, replies, { token })).json().pending[0];
  await manage('revoke', { phoneId: a.id });
  for (const port of [localPort, ready.port]) {
    for (const route of compareRoutes) {
      const denied = await call(port, route, { token });
      assert.equal(denied.status, 403);
      assert.deepEqual(denied.json(), { error: 'access_revoked' });
    }
  }
  assert.equal((await call(ready.port, followups, { token, body: { ...next, checkOnly: true } })).status, 403);
  await manage('permission', { phoneId: a.id, channel: 'remote', value: 'read' });
  assert.deepEqual((await call(ready.port, followups, { token, body: { ...next, checkOnly: true } })).json(), nextResult.json());
  assert.equal((await call(ready.port, followups, { token, body: { ...next, requestId: randomUUID() }, headers: taskHeaders() })).status, 403);
  assert.equal((await call(ready.port, replies, { token, body: { ...decline, id: pending.id } })).status, 403);
  await manage('permission', { phoneId: a.id, channel: 'remote', value: 'readWrite' });
  assert.equal((await call(ready.port, replies, { token, body: { ...decline, id: pending.id } })).json().error, 'interaction_missing');
  // Begin a write with only a byte of the body, then cycle authorization before sending the rest.
  const partial = JSON.stringify({ ...post, requestId: randomUUID() });
  let upload!: ReturnType<typeof request>;
  const uploadStatus = new Promise<number>((resolve, reject) => {
    upload = request({ host: '127.0.0.1', port: ready.port, path: followups, method: 'POST',
      headers: { ...taskHeaders(), Authorization: 'Bearer ' + token, 'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(partial) },
      ca: ident.cert, checkServerIdentity: () => undefined, agent: false }, response => {
        response.resume();
        resolve(response.statusCode!);
      });
    upload.once('error', reject);
    upload.write(partial.slice(0, 1));
  });
  await delay(100);
  await manage('permission', { phoneId: a.id, channel: 'remote', value: 'none' });
  await manage('permission', { phoneId: a.id, channel: 'remote', value: 'readWrite' });
  upload.end(partial.slice(1));
  assert.equal(await uploadStatus, 403);
  const unused = await invite();
  await manage('remove', { phoneId: a.id });
  assert.equal((await call(localPort, '/v2/pair', { body: a.proof(unused) })).status, 403);
  assert.equal((await call(ready.port, '/v2/device', { token })).status, 401);
  assert.equal((await call(ready.port, '/v2/device', { token: other })).status, 200);
  await manage('revokeAll');
  assert.equal((await manage('list')).length, 1);
  assert.equal((await call(ready.port, '/v2/device', { token: other })).status, 403);
  await manage('unbindAll');
  assert.equal((await manage('list')).length, 0);
  assert.equal((await call(localPort, '/v2/pair', { body: b.proof(unused) })).status, 403);
  assert.equal((await call(ready.port, '/v2/device', { token: other })).status, 401);
  const race = await invite();
  const racers = await Promise.all([
    call(localPort, '/v2/pair', { body: a.proof(race) }),
    call(ready.port, '/v2/pair', { body: b.proof(race) }),
  ]);
  assert.deepEqual(racers.map(row => row.status).sort(), [200, 403]);
  assert.equal((await manage('list')).length, 1);
  const winner = racers.find(row => row.status === 200)!.json().token;
  const profile = await call(ready.port, '/v2/device', { token: winner });
  assert.equal(profile.status, 200);
  const presenceId = profile.json().presenceId;
  assert.match(presenceId, /^[a-f\d-]{36}$/);
  const watch = `/v2/device?watch=${presenceId}`;
  assert.equal((await call(ready.port, watch)).status, 401);

  const owner = (await manage('list'))[0].id;
  const revoked = call(ready.port, watch, { token: winner });
  await delay(100);
  await manage('permission', { phoneId: owner, channel: 'remote', value: 'none' });
  assert.equal((await revoked).status, 403);
  await manage('permission', { phoneId: owner, channel: 'remote', value: 'read' });
  await manage('permission', { phoneId: owner, channel: 'lan', value: 'read' });

  const stoppedAt = Date.now();
  const lanStop = call(localPort, watch, { token: winner });
  const remoteStop = call(ready.port, watch, { token: winner });
  await delay(100);
  child.stdin.end('quit\n');
  for (const response of await Promise.all([lanStop, remoteStop])) {
    assert.equal(response.status, 200);
    assert.deepEqual(response.json(), { presenceId, stopped: true });
  }
  assert.ok(Date.now() - stoppedAt < 2_000);
});

test('custom Iroh relays validate DNS HTTPS origins and disallow fallback announcements', { timeout: 10000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-custom-relay-'));
  const state = path.join(temp, 'iroh');
  const config = path.join(temp, 'desktop-relay.txt');
  t.after(() => rm(temp, { recursive: true, force: true }));
  assert.equal(configuredRelay(state), undefined);
  await writeFile(config, ' \r\n');
  assert.equal(configuredRelay(state), undefined);
  for (const invalid of [
    'http://relay.example.test', 'https://127.0.0.1', 'https://0x7f.1', 'https://[::1]',
    'https://relay.example.test/path', 'https://relay.example.test/.', 'https://relay.example.test/?',
    'https://relay.example.test/#', 'https://user@relay.example.test', 'https://relay.example.test:65536',
    'https://relay.example.test:0', 'https://bad_host.example.test', 'a'.repeat(1024),
  ]) {
    await writeFile(config, invalid);
    assert.throws(() => configuredRelay(state), undefined, invalid);
  }
  const invalid = new IrohSidecar(state, 47831, () => assert.fail('An invalid configuration launched Iroh'));
  invalid.start();
  assert.equal(invalid.endpoint, undefined);
  invalid.stop();
  await writeFile(config, 'HTTPS://Relay.Example.Test:8443\r\n');
  const relay = 'https://relay.example.test:8443/';
  assert.equal(configuredRelay(state), relay);
  const endpointId = 'a'.repeat(64);
  const advertisement = { type: 'ready', endpointId, relayUrl: relay, customRelay: true };
  const bridge = (expected: string) => {
    const ready = JSON.parse(expected);
    console.log(JSON.stringify({ type: 'ready', endpointId: 'b'.repeat(64), relayUrl: 'https://public.example.test/' }));
    console.log(JSON.stringify({ ...ready, endpointId: 'b'.repeat(64), relayUrl: 'https://other.example.test/' }));
    process.stdin.once('data', () => console.log(expected));
    process.stdin.resume();
  };
  let child;
  const sidecar = new IrohSidecar(state, 47831, (_state, _port, selected) => {
    assert.equal(selected, relay);
    child = spawn(process.execPath, ['-e', `(${bridge.toString()})(process.argv[1])`, JSON.stringify(advertisement)],
      { stdio: 'pipe', windowsHide: true });
    return child;
  });
  sidecar.start();
  t.after(() => sidecar.stop());
  await delay(250);
  assert.equal(sidecar.endpoint, undefined);
  child!.stdin.write('ready');
  assert.deepEqual(await until(async () => sidecar.endpoint, 'Missing configured custom relay'),
    { endpointId, relayUrl: relay, customRelay: true });
});

test('private commands keep pairing payloads and desktop status out of a regular stdout file', { timeout: 12000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-iroh-logs-'));
  const outputPath = path.join(temp, 'stdout.log');
  const log = await open(outputPath, 'w');
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(await freePort()),
    '--lan', hostAddress, '--state-dir', path.join(temp, 'state'), '--codex-home', path.join(temp, 'logs'), '--project', temp, '--iroh', '--private-stdio'],
    { windowsHide: true, stdio: ['pipe', log.fd, 'pipe'] });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  child.stderr.resume();
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.stdin.end('quit\n');
    const force = setTimeout(() => child.kill(), 2000);
    try { await closed; } finally { clearTimeout(force); }
    await log.close();
    await rm(temp, { recursive: true, force: true });
  });
  await until(async () => (await readFile(outputPath, 'utf8')).includes('Iroh 外网入口已就绪') || undefined,
    'Iroh did not become ready');
  child.stdin.write('desktop-status\ndesktop-read {"id":"Log","path":"/v2/device"}\nfollowup-pairing {"id":"Log"}\npair\nusb\n');
  const text = await until(async () => {
    const current = await readFile(outputPath, 'utf8');
    if ((current.match(/"error":"private_output_required"/g) ?? []).length === 1) return current;
  }, 'Expected each command to refuse a regular output file');
  assert.equal(/"code":|"pin":|"type":"(?:desktop-(?:status|read)|followup-pairing)"|\x1b\[97;40m/.test(text), false);
});

test('desktop status works over private pipes with pairing output disabled', { timeout: 12000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-desktop-status-'));
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(await freePort()),
    '--lan', hostAddress, '--state-dir', path.join(temp, 'state'), '--codex-home', path.join(temp, 'logs'), '--project', temp, '--iroh'],
    { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  const output = createInterface({ input: child.stdout });
  const statuses: string[] = [];
  child.stderr.resume();
  let ready = false;
  output.on('line', (line) => {
    if (line.includes('Iroh 外网入口已就绪')) ready = true;
    if (line.startsWith('{')) statuses.push(line);
  });
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.stdin.end('quit\n');
    const force = setTimeout(() => child.kill(), 2000);
    try { await closed; } finally { clearTimeout(force); }
    output.close();
    await rm(temp, { recursive: true, force: true });
  });
  await until(async () => ready || undefined, 'Iroh did not become ready');
  child.stdin.write('desktop-status\ndesktop-read {"id":"NoOptIn","path":"/v2/device"}\npair\n');
  await until(async () => statuses.length >= 2 || undefined, 'Missing desktop control responses');
  const status = JSON.parse(statuses[0]);
  assert.equal(status.type, 'desktop-status');
  assert.equal(status.remoteState, 'ready');
  assert.equal(status.iroh, true);
  assert.equal(status.relay, true);
  assert.equal(new URL(status.lanUrls[0]).hostname, hostAddress);
  assert.deepEqual(JSON.parse(statuses[1]), { type: 'pairing_error', command: 'pair', error: 'private_output_required' });
});

test('an abruptly terminated private-stdio owner releases the service listener', { timeout: 12000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-desktop-owner-'));
  const state = path.join(temp, 'state');
  const port = await freePort();
  const ownerCode = `
    import { spawn } from 'node:child_process';
    const child = spawn(process.execPath, ['--input-type=module', '-e', ${JSON.stringify(runner)}, '--', ...process.argv.slice(1)], {
      windowsHide: true, stdio: 'pipe',
    });
    console.log('child-pid ' + child.pid);
    child.stdout.pipe(process.stdout, { end: false });
    child.stderr.resume();
  `;
  const owner = spawn(process.execPath, ['--input-type=module', '-e', ownerCode, '--', '--port', String(port),
    '--lan', hostAddress, '--state-dir', state, '--codex-home', path.join(temp, 'no-history'), '--project', temp, '--iroh', '--private-stdio'],
    { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => owner.once('close', () => resolve()));
  const output = createInterface({ input: owner.stdout });
  owner.stderr.resume();
  let servicePid: number | undefined;
  let nativePid: number | undefined;
  let ready = false;
  output.on('line', (line) => {
    const pid = /^child-pid (\d+)$/.exec(line);
    if (pid) servicePid = Number(pid[1]);
    if (line.includes('Iroh 外网入口已就绪')) ready = true;
  });
  const alive = (pid: number) => {
    try { process.kill(pid, 0); return true; }
    catch (error) { if ((error as NodeJS.ErrnoException).code === 'ESRCH') return false; throw error; }
  };
  t.after(async () => {
    if (owner.exitCode === null && owner.signalCode === null) owner.kill();
    await closed;
    output.close();
    for (const pid of [servicePid, nativePid]) if (pid && alive(pid)) process.kill(pid);
    await rm(temp, { recursive: true, force: true });
  });
  await until(async () => (ready && servicePid) || undefined, 'Service did not start under its owner');
  nativePid = JSON.parse(await readFile(path.join(state, 'iroh', 'fixture-connection.json'), 'utf8')).pid;
  owner.kill();
  await closed;
  await until(async () => (!alive(servicePid!) && !alive(nativePid!)) || undefined, 'Service or native bridge survived the owner');

  const listener = createServer();
  await new Promise<void>((resolve, reject) => listener.once('error', reject).listen(port, '127.0.0.1', resolve));
  await new Promise<void>((resolve) => listener.close(() => resolve()));
});

test('closing the owner pipe terminates the native bridge even without a quit command', { timeout: 10000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-iroh-owner-'));
  const child = spawn(process.execPath, ['--input-type=module', '-e', fixtureSupervisor, '--', temp, '47831'],
    { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  child.stdout.resume();
  child.stderr.resume();
  t.after(async () => {
    child.stdin.destroy();
    const force = setTimeout(() => child.kill(), 2000);
    try { await closed; } finally { clearTimeout(force); }
    await rm(temp, { recursive: true, force: true });
  });
  const native = await until(async () => {
    try { return JSON.parse(await readFile(path.join(temp, 'fixture-connection.json'), 'utf8')); }
    catch { return undefined; }
  }, 'Native fixture did not start');
  assert.doesNotThrow(() => process.kill(native.pid, 0));
  child.stdin.destroy();
  await closed;
  assert.throws(() => process.kill(native.pid, 0), { code: 'ESRCH' });
});

test('publishes a remote-only invitation and withholds invitations when neither entry is ready', { timeout: 12000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-remote-only-'));
  const state = path.join(temp, 'state');
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--',
    '--state-dir', state, '--codex-home', path.join(temp, 'codex'), '--project', temp, '--iroh', '--private-stdio'],
    { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  const output = createInterface({ input: child.stdout });
  child.stderr.resume();
  const replies: any[] = [];
  output.on('line', line => { if (line.startsWith('{')) replies.push(JSON.parse(line)); });
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.stdin.end('quit\n');
    const force = setTimeout(() => child.kill(), 2000);
    try { await closed; } finally { clearTimeout(force); }
    output.close();
    await rm(temp, { recursive: true, force: true });
  });
  const status = (expected: string) => until(async () => {
    child.stdin.write('desktop-status\n');
    const index = replies.findIndex(row => row.remoteState === expected);
    return index >= 0 ? replies.splice(index, 1)[0] : undefined;
  }, 'Missing expected remote phase');
  const starting = await status('starting');
  assert.deepEqual(starting.lanUrls, []);
  const active = await status('ready');
  assert.deepEqual(active.lanUrls, []);
  child.stdin.write('pair\n');
  const invite = await until(async () => replies.find(row => row.v === 2), 'Missing remote-only invite');
  assert.deepEqual(invite.lanUrls, []);
  assert.equal(invite.url, undefined);
  assert.ok(invite.iroh?.endpointId);
  await writeFile(path.join(state, 'iroh', 'fixture-no-relay'), '');
  const unavailable = await status('unavailable');
  assert.deepEqual(unavailable.lanUrls, []);
  child.stdin.write('pair\n');
  await until(async () => replies.find(row => row.error === 'connection_unavailable'), 'An offline service should not issue an invite');
});
