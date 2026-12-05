import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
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
  import { FollowupRequests } from ${JSON.stringify(new URL('../followup-requests.ts', import.meta.url).href)};
  const launch = (state, port) => spawn(process.execPath, ['--input-type=module', '-e', ${JSON.stringify(fixtureSupervisor)}, '--', state, String(port)], {
    windowsHide: true, stdio: 'pipe',
  });
  let writes = 0;
  const finish = FollowupRequests.prototype.finish;
  let rejectNextReceiptWrite = false;
  FollowupRequests.prototype.finish = function(key, record) {
    if (rejectNextReceiptWrite) {
      rejectNextReceiptWrite = false;
      throw new Error('Simulated temporary receipt-file contention');
    }
    return finish.call(this, key, record);
  };
  await main(launch, async (input) => {
    assert.equal(input.remote, true);
    assert.equal(input.allowQueue, false);
    assert.equal(input.canStart(), true);
    if (input.text === 'Desktop owns the session') {
      assert.deepEqual(input.remoteContext, []);
      input.persistRemoteExchange({ turnId: input.lastTurnId, clientUserMessageId: input.clientUserMessageId,
        text: input.text, answer: 'Answer from snapshot' });
      rejectNextReceiptWrite = true;
      return { turnId: input.lastTurnId };
    }
    if (input.text === 'Continue from snapshot') {
      assert.deepEqual(input.remoteContext, [{text: 'Desktop owns the session', answer: 'Answer from snapshot'}]);
      return { turnId: input.lastTurnId };
    }
    assert.equal(input.text, 'Remote fixture');
    return { turnId: 'fixture-turn-' + ++writes };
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
  const journal = path.join(home, 'sessions');
  await Promise.all([root, privateRoot, journal].map((directory) => mkdir(directory, { recursive: true })));
  const ident = new Identity(state);
  const oldToken = 'A'.repeat(43);
  const digest = createHash('sha256').update(oldToken).digest('hex');
  await writeFile(path.join(state, 'phone.json'), JSON.stringify({ digest }));
  const png = await sharp({ create: { width: 12, height: 6, channels: 3, background: '#168777' } }).png().toBuffer();
  const row = (type: string, payload: object) => JSON.stringify({ timestamp: '2026-12-03T00:00:00Z', type, payload }) + '\n';
  const doc = (cwd: string, text: string) => row('session_meta', { id: 'shared-id', cwd, source: 'vscode' }) +
    row('event_msg', { type: 'task_started', turn_id: 'turn-id' }) +
    row('event_msg', { type: 'user_message', turn_id: 'turn-id', message: text, images: [`data:image/png;base64,${png.toString('base64')}`] }) +
    row('event_msg', { type: 'task_complete', turn_id: 'turn-id' });
  await writeFile(path.join(journal, 'rollout-shared.jsonl'), doc(root, 'public fixture'));
  await writeFile(path.join(journal, 'rollout-private.jsonl'), doc(privateRoot, 'private fixture'));

  const localPort = await freePort();
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(localPort),
    '--state-dir', state, '--codex-home', home, '--project', root, '--iroh', '--private-stdio'], { windowsHide: true, stdio: 'pipe' });
  const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
  const output = createInterface({ input: child.stdout });
  let stderr = '';
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
  const invites: any[] = [];
  const errors: any[] = [];
  const desktopStatuses: any[] = [];
  const followupCodes: any[] = [];
  const revocations: any[] = [];
  const lines: string[] = [];
  output.on('line', (line) => {
    if (line.startsWith('{"v":1,')) invites.push(JSON.parse(line));
    else if (line.startsWith('{"type":"pairing_error"')) errors.push(JSON.parse(line));
    else if (line.startsWith('{"type":"desktop-status"')) desktopStatuses.push(JSON.parse(line));
    else if (line.startsWith('{"type":"followup-pairing"')) followupCodes.push(JSON.parse(line));
    else if (line.startsWith('{"type":"revoke-phones"')) revocations.push(JSON.parse(line));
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
      const req = request({ host: '127.0.0.1', port, path: route, method, headers, ca: ident.cert,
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
    const reply = await call(localPort, '/v2/device', { token: oldToken }).catch(() => undefined);
    if (reply?.status === 200) return reply;
  }, 'Local HTTPS did not start');
  const connection = path.join(state, 'iroh', 'fixture-connection.json');
  const stdoutReady = () => until(async () => {
    const reply = await call(localPort, '/v2/device', { token: oldToken });
    if (reply.status === 200 && reply.json().device.iroh) return reply.json().device.iroh;
  }, 'Ready message was not advertised');
  const readConnection = async () => JSON.parse(await readFile(connection, 'utf8')) as { port: number; pid: number; endpointId: string };
  const advertisement = await stdoutReady();
  const ready = await readConnection();
  const checkDesktopStatus = async (iroh: boolean, relay: boolean) => {
    child.stdin.write('desktop-status\n');
    assert.deepEqual(await until(async () => desktopStatuses.shift(), 'Missing desktop-status response'),
      { type: 'desktop-status', iroh, relay });
  };
  assert.notEqual(ready.port, localPort);
  assert.deepEqual(advertisement, { endpointId: ready.endpointId, relayUrl });
  await checkDesktopStatus(true, true);
  const disableRelay = path.join(state, 'iroh', 'fixture-no-relay');
  await writeFile(disableRelay, '');
  await until(async () => {
    const active = (await call(localPort, '/v2/device', { token: oldToken })).json().device.iroh;
    if (active && !active.relayUrl) return true;
  }, 'The original endpoint should remain available without a relay');
  await checkDesktopStatus(true, false);
  await rm(disableRelay);
  await until(async () => {
    if ((await call(localPort, '/v2/device', { token: oldToken })).json().device.iroh?.relayUrl === relayUrl) return true;
  }, 'The restored relay was not advertised');
  await checkDesktopStatus(true, true);
  assert.equal((await call(localPort, '/v2/device')).status, 401);
  assert.equal((await call(ready.port, '/v2/device')).status, 401);
  const remoteDevice = await call(ready.port, '/v2/device', { token: oldToken });
  assert.equal(remoteDevice.status, 200);
  assert.equal(remoteDevice.fingerprint, ident.fingerprint);
  assert.deepEqual(remoteDevice.json().device.iroh, advertisement);

  const rootId = project(root).id;
  const session = `/v2/sessions/codex/${rootId}/shared-id`;
  const [oldPhone] = new Identity(state).phones();
  child.stdin.write("followup-pairing " + JSON.stringify({ id: "RemoteGuard", phoneId: oldPhone.id }) + "\n");
  const scope = await until(async () => followupCodes.shift(), 'Missing local follow-up authorization code');
  assert.equal(scope.status, 200);
  const authorization = '/v2/device/authorize-followup';
  const body = { code: scope.data.code };
  assert.equal((await call(ready.port, authorization, { token: oldToken, body })).json().error, 'iroh_read_only');
  assert.equal((await call(localPort, authorization, { token: oldToken, body })).json().authorized, true);
  assert.equal((await call(localPort, '/v2/device', { token: oldToken })).json().device.tools[0].capabilities.followup, true);
  const remoteCapabilities = (await call(ready.port, '/v2/device', { token: oldToken })).json().device.tools[0].capabilities;
  assert.equal(remoteCapabilities.followup, undefined);
  assert.equal(remoteCapabilities.followupPairing, undefined);
  assert.equal(remoteCapabilities.remoteFollowupPairing, true);
  const remoteWrite = await call(ready.port, `${session}/followups`, {
    token: oldToken, body: { requestId: 'eea9c756-6ee7-4b54-9330-5d64d2115480', text: 'Fixture' },
  });
  assert.equal(remoteWrite.status, 403);
  assert.equal(remoteWrite.json().error, 'followup_not_authorized');
  assert.equal((await call(ready.port, `${session}/activity`)).status, 401);
  const remoteActivity = await call(ready.port, `${session}/activity`, { token: oldToken });
  assert.equal(remoteActivity.status, 200);
  assert.deepEqual(remoteActivity.json(), { turns: [{ id: 'turn-id', order: 0, status: 'completed', updatedAt: '2026-12-03T00:00:00.000Z' }] });
  assert.equal((await call(ready.port, `/v2/sessions/codex/${project(privateRoot).id}/shared-id/activity`, { token: oldToken })).status, 404);
  const remoteList = await call(ready.port, '/v2/sessions', { token: oldToken });
  assert.equal(remoteList.status, 200);
  assert.deepEqual(remoteList.json().sessions.map((item: any) => item.projectId), [rootId]);
  const readable = await call(ready.port, session, { token: oldToken });
  assert.equal(readable.status, 200);
  const message = readable.json().turns[0].messages[0];
  assert.equal(message.text, 'public fixture');
  const image = `${session}/images/${message.content[1].id}?size=original`;
  assert.equal((await call(ready.port, image)).status, 401);
  assert.deepEqual((await call(ready.port, image, { token: oldToken })).data, png);
  assert.equal((await call(ready.port, `${session}/directory`, { token: oldToken })).status, 200);
  assert.equal((await call(ready.port, `/v2/sessions/codex/${project(privateRoot).id}/shared-id`, { token: oldToken })).status, 404);
  assert.equal((await call(ready.port, '/v1/sessions/shared-id', { token: oldToken })).status, 200);
  assert.equal((await call(ready.port, `https://127.0.0.1:${localPort}/v2/device`, { token: oldToken })).status, 404);
  assert.equal((await call(ready.port, '/v2/device/unbind', { token: oldToken })).status, 404);
  assert.equal((await call(ready.port, '/v2/device/unbind', { token: oldToken, body: {} })).status, 405);
  assert.equal((await call(ready.port, '/v2/device', { token: oldToken, method: 'GET', body: {} })).status, 400);

  const redeem = '/v2/pair/remote';
  const wrong = { code: 'C'.repeat(43) };
  assert.equal((await call(ready.port, redeem, { body: wrong })).status, 403);
  const invite = (command: string) => {
    child.stdin.write(`${command}\n`);
    return until(async () => invites.shift(), `Missing ${command} response`);
  };
  const invitation = await invite('pair');
  assert.deepEqual(invitation.iroh, advertisement);
  assert.equal(invitation.v, 1);
  assert.equal(invitation.url, `https://127.0.0.1:${localPort}`);
  assert.equal(invitation.pin, ident.fingerprint);
  assert.equal(invitation.pairVia, undefined);
  for (const route of ['/v1/pair', '/v2/pair']) {
    assert.equal((await call(ready.port, route, { body: { code: invitation.code } })).status, 405);
  }
  assert.equal((await call(ready.port, redeem, { body: { code: invitation.code } })).status, 403);
  const superseded = await invite('pair-remote');
  const remoteInvite = await invite('pair-remote');
  assert.equal(remoteInvite.v, 1);
  assert.equal(remoteInvite.pairVia, 'iroh');
  assert.equal(remoteInvite.pin, ident.fingerprint);
  assert.equal(remoteInvite.url, invitation.url);
  assert.deepEqual(remoteInvite.iroh, advertisement);
  const remoteBody = { code: remoteInvite.code, scope: 'followup' };
  assert.equal((await call(ready.port, redeem, { body: wrong })).status, 403);
  assert.equal((await call(ready.port, redeem, { body: { code: superseded.code } })).status, 403);
  assert.equal((await call(localPort, redeem, { body: remoteBody })).status, 404);
  assert.equal((await call(localPort, '/v2/pair', { body: remoteBody })).status, 403);
  assert.equal((await call(ready.port, `${redeem}?via=iroh`, { body: remoteBody })).status, 405);
  const redemptions = await Promise.all([call(ready.port, redeem, { body: remoteBody }), call(ready.port, redeem, { body: remoteBody })]);
  assert.deepEqual(redemptions.map(({ status }) => status).sort(), [200, 403]);
  const redeemed = redemptions.find(({ status }) => status === 200)!;
  assert.equal(redeemed.fingerprint, ident.fingerprint);
  const remoteToken = redeemed.json().token;
  assert.deepEqual(redeemed.json().device.iroh, advertisement);
  assert.equal((await call(ready.port, redeem, { body: remoteBody })).status, 403);
  assert.equal((await call(ready.port, session, { token: remoteToken })).status, 200);
  assert.deepEqual((await call(ready.port, image, { token: remoteToken })).data, png);
  assert.equal(redeemed.json().device.tools[0].capabilities.followup, undefined);
  const followupRoute = `${session}/followups`;
  const writeBody = { requestId: 'da9c7560-6ee7-4b54-9330-5d64d2115480', text: 'Remote fixture' };
  assert.equal((await call(ready.port, followupRoute, { token: remoteToken, body: writeBody })).status, 403);
  const writableInvite = await invite('pair-remote write');
  const writable = await call(ready.port, redeem, { body: { code: writableInvite.code, scope: 'read' } });
  assert.equal(writable.status, 200);
  const writeToken = writable.json().token;
  const clientMessageId = (requestId: string) => followupClientMessageId(followupRequestKey(
    createHash('sha256').update(writeToken).digest('hex'), rootId, 'shared-id', requestId));
  assert.equal(writable.json().device.tools[0].capabilities.followup, true);
  assert.equal(writable.json().device.tools[0].capabilities.safeFollowup, true);
  assert.equal((await call(localPort, '/v2/device', { token: writeToken })).json().device.tools[0].capabilities.safeFollowup, true);
  assert.equal((await call(localPort, '/v2/device', { token: oldToken })).json().device.tools[0].capabilities.safeFollowup, undefined);
  assert.equal((await call(ready.port, '/v2/device', { token: writeToken })).json().device.tools[0].capabilities.followup, true);
  for (const route of [followupRoute + '?extra=1', followupRoute + '/', followupRoute.replace('codex', 'opencode'),
    followupRoute.replace('/shared-id/', '/%73hared-id/'), '/v2/device/unbind', authorization]) {
    assert.equal((await call(ready.port, route, { token: writeToken, body: writeBody })).status, 405);
  }
  assert.equal((await call(ready.port, followupRoute, { body: writeBody })).status, 401);
  assert.equal((await call(ready.port, followupRoute.replace(rootId, project(privateRoot).id),
    { token: writeToken, body: writeBody })).status, 404);
  const sent = await call(ready.port, followupRoute, { token: writeToken, body: writeBody,
    headers: { 'x-clovertap-followup-queue': '1' } });
  assert.equal(sent.status, 202);
  assert.deepEqual(sent.json(), { status: 'accepted', turnId: 'fixture-turn-1', requestId: writeBody.requestId,
    clientUserMessageId: clientMessageId(writeBody.requestId) });
  const lockedBody = { requestId: 'a904cc6a-1567-4b1f-be74-94dded92b19a', text: 'Desktop owns the session' };
  const locked = await call(ready.port, followupRoute, { token: writeToken, body: lockedBody });
  assert.equal(locked.status, 202, locked.data.toString());
  assert.equal(locked.json().turnId, 'turn-id');
  assert.deepEqual((await call(ready.port, followupRoute, { token: writeToken, body: { ...lockedBody, checkOnly: true } })).json(), locked.json());
  const detail = (await call(ready.port, session, { token: remoteToken })).json();
  assert.deepEqual(detail.turns[0].messages.slice(-2).map((message: {text: string; clientUserMessageId?: string}) =>
    [message.text, message.clientUserMessageId]), [
      ['Desktop owns the session', locked.json().clientUserMessageId], ['Answer from snapshot', undefined],
    ]);
  assert.equal((await call(ready.port, followupRoute, { token: writeToken,
    body: { requestId: 'a84cbb4f-0c41-4cb0-bf85-45930c41d547', text: 'Continue from snapshot' } })).status, 202);
  assert.deepEqual((await call(ready.port, followupRoute, { token: writeToken, body: writeBody })).json(), sent.json());
  assert.deepEqual((await call(ready.port, followupRoute,
    { token: writeToken, body: { ...writeBody, checkOnly: true } })).json(), sent.json());
  const localBody = { ...writeBody, requestId: 'da9c7560-6ee7-4b54-9330-5d64d2115481' };
  const localWrite = await call(localPort, followupRoute, { token: writeToken, body: localBody,
    headers: { 'x-clovertap-followup-queue': '1' } });
  assert.deepEqual(localWrite.json(), { status: 'accepted', turnId: 'fixture-turn-2', requestId: localBody.requestId,
    clientUserMessageId: clientMessageId(localBody.requestId) });
  assert.notEqual(localWrite.json().clientUserMessageId, sent.json().clientUserMessageId);
  assert.equal((await call(localPort, '/v2/device', { token: oldToken })).status, 200);

  process.kill(ready.pid);
  await until(async () => {
    const reply = await call(localPort, '/v2/device', { token: oldToken });
    if (reply.status === 200 && !reply.json().device.iroh) return reply;
  }, 'Exited sidecar retained its advertised address');
  await checkDesktopStatus(false, false);
  child.stdin.write('pair-remote\n');
  assert.deepEqual(await until(async () => errors.shift(), 'Missing Iroh-unavailable response'),
    { type: 'pairing_error', command: 'pair-remote', error: 'iroh_unavailable' });
  assert.match(stderr, /Iroh.+USB 和局域网仍可使用/);
  const recovered = await stdoutReady();
  const replacement = await readConnection();
  assert.notEqual(replacement.pid, ready.pid);
  assert.deepEqual(recovered, advertisement);
  assert.equal((await call(localPort, '/v2/device', { token: oldToken })).status, 200);
  assert.ok(lines.some((line) => line.includes('Iroh 外网入口已就绪')));

  const paired = await call(localPort, '/v2/pair', { body: { code: invitation.code } });
  assert.equal(paired.status, 200);
  const newToken = paired.json().token;
  assert.deepEqual(paired.json().device.iroh, advertisement);
  assert.equal((await call(ready.port, session, { token: oldToken })).status, 200);
  assert.equal((await call(ready.port, session, { token: newToken })).status, 200);
  assert.equal((await call(localPort, '/v2/device/unbind', { token: newToken, body: {} })).status, 200);
  assert.equal((await call(ready.port, session, { token: newToken })).status, 401);
  assert.equal((await call(ready.port, session, { token: remoteToken })).status, 200);
  assert.equal((await call(localPort, '/v2/device/unbind', { token: remoteToken, body: {} })).status, 200);
  assert.equal((await call(ready.port, session, { token: remoteToken })).status, 401);
  assert.equal((await call(ready.port, session, { token: oldToken })).status, 200);
  const cancelled = await invite('pair-remote');
  child.stdin.write('revoke-phones {"id":"RemoteGuard"}\n');
  assert.deepEqual(await until(async () => revocations.shift(), 'Missing private revocation acknowledgment'),
    { type: 'revoke-phones', id: 'RemoteGuard', status: 200, data: { revoked: true } });
  assert.equal((await call(localPort, '/v2/device', { token: oldToken })).status, 401);
  assert.equal((await call(ready.port, followupRoute, { token: writeToken, body: writeBody })).status, 401);
  assert.equal((await call(ready.port, redeem, { body: { code: cancelled.code } })).status, 403);

  child.stdin.end('quit\n');
  await closed;
  assert.throws(() => process.kill(replacement.pid, 0), { code: 'ESRCH' });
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
    '--state-dir', path.join(temp, 'state'), '--codex-home', path.join(temp, 'logs'), '--project', temp, '--iroh', '--private-stdio'],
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
  child.stdin.write('desktop-status\ndesktop-read {"id":"Log","path":"/v2/device"}\nfollowup-pairing {"id":"Log"}\npair\nusb\npair-remote\n');
  const text = await until(async () => {
    const current = await readFile(outputPath, 'utf8');
    if ((current.match(/"error":"private_output_required"/g) ?? []).length === 3) return current;
  }, 'Expected each command to refuse a regular output file');
  assert.equal(/"code":|"pin":|"type":"(?:desktop-(?:status|read)|followup-pairing)"|\x1b\[97;40m/.test(text), false);
});

test('desktop status works over private pipes with pairing output disabled', { timeout: 12000 }, async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-desktop-status-'));
  const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(await freePort()),
    '--state-dir', path.join(temp, 'state'), '--codex-home', path.join(temp, 'logs'), '--project', temp, '--iroh'],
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
  child.stdin.write('desktop-status\ndesktop-read {"id":"NoOptIn","path":"/v2/device"}\npair-remote\n');
  await until(async () => statuses.length >= 2 || undefined, 'Missing desktop control responses');
  assert.deepEqual(statuses.map((line) => JSON.parse(line)), [
    { type: 'desktop-status', iroh: true, relay: true },
    { type: 'pairing_error', command: 'pair-remote', error: 'private_output_required' },
  ]);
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
    '--state-dir', state, '--codex-home', path.join(temp, 'no-history'), '--project', temp, '--iroh', '--private-stdio'],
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

  // Windows can release the socket after the process has already exited.
  await until(async () => {
    const listener = createServer();
    try {
      await new Promise<void>((resolve, reject) => listener.once('error', reject).listen(port, '127.0.0.1', resolve));
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === 'EADDRINUSE') return undefined;
      throw error;
    }
    await new Promise<void>((resolve, reject) => listener.close((error) => error ? reject(error) : resolve()));
    return true;
  }, 'The former service listener did not release its port');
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
