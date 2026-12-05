import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { appendFile, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { request } from 'node:https';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { followupClientMessageId, followupRequestKey } from '../followup-requests.ts';
import { Identity } from '../identity.ts';
import { project } from '../projects.ts';

const runner = `
  import { appendFile, access } from 'node:fs/promises';
  import { setTimeout as delay } from 'node:timers/promises';
  import { main } from ${JSON.stringify(new URL('../main.ts', import.meta.url).href)};
  import { CodexFollowupError } from ${JSON.stringify(new URL('../codex-followup.ts', import.meta.url).href)};
  const record = process.argv.pop();
  await main(undefined, async ({ canStart, onState, ...input }) => {
    if (!canStart()) throw new Error('unexpected authorization loss');
    if ('remote' in input) throw new Error('unexpected restricted mode for a local-only grant');
    await appendFile(record, JSON.stringify(input) + '\\n');
    await delay(150);
    if (input.text === 'Simulated lost reply') throw new Error('lost result');
    if (input.threadId === 'interrupted-owner') throw new CodexFollowupError('desktop_resume_required');
    if (input.threadId === 'locked' || input.threadId === 'lost-queue') {
      if (!input.allowQueue) throw new CodexFollowupError('session_busy');
      return { queuedSubmissionId: 'queue-' + input.threadId };
    }
    if (input.threadId === 'provider' || input.threadId === 'approval') {
      const turnId = 'native-' + input.threadId;
      const row = (type, fields = {}) => JSON.stringify({
        timestamp: '2026-12-03T00:01:00Z', type: 'event_msg', payload: { type, turn_id: turnId, ...fields },
      }) + '\\n';
      const recovered = input.threadId === 'approval';
      await appendFile(input.rolloutPath,
        row('task_started') + row('user_message', { message: input.text }) +
        (recovered ? row('agent_message', { message: 'The real answer after denial' }) : '') + row('task_complete'));
      void (async () => {
        const signal = record + '.' + input.threadId;
        for (let attempt = 0; attempt < 100; attempt++) {
          if (await access(signal).then(() => true, () => false)) {
            onState({ turnId, code: recovered ? 'interaction_required' : 'execution_failed' });
            if (!recovered) onState({ turnId, code: 'outcome_unknown' });
            return;
          }
          await delay(30, undefined, { ref: false });
        }
      })();
      return { turnId };
    }
    return { turnId: 'accepted-' + input.threadId };
  });
`;

async function freePort() {
  const server = createServer();
  await new Promise<void>((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
  const { port } = server.address() as { port: number };
  await new Promise<void>((resolve) => server.close(() => resolve()));
  return port;
}

const row = (type: string, payload: object) =>
  JSON.stringify({ timestamp: '2026-12-03T00:00:00Z', type, payload }) + '\n';

test('local Codex follow-ups require a separate grant and persist accepted, queued, and uncertain submissions', { timeout: 18000 }, async (t) => {
  const temporary = await mkdtemp(path.join(tmpdir(), 'clover-followup-'));
  const state = path.join(temporary, 'state');
  const home = path.join(temporary, 'codex');
  const shared = path.join(temporary, 'shared');
  const cwd = path.join(shared, 'actual-cwd');
  const privateRoot = path.join(temporary, 'private');
  const log = path.join(home, 'sessions');
  const record = path.join(temporary, 'invocations.jsonl');
  let stop: (() => Promise<void>) | undefined;
  t.after(async () => { await stop?.(); await rm(temporary, { recursive: true, force: true }); });
  await Promise.all([log, cwd, privateRoot].map((dir) => mkdir(dir, { recursive: true })));
  const identity = new Identity(state);
  const original = 'A'.repeat(43);
  const oldDigest = createHash('sha256').update(original).digest('hex');
  await writeFile(path.join(state, 'phone.json'), JSON.stringify({ digest: oldDigest }));
  const projectId = project(await realpath(shared)).id;
  const pathFor = (id: string, owner = projectId) => `/v2/sessions/codex/${owner}/${id}/followups`;
  const correlation = (threadId: string, requestId: string) => ({
    requestId, clientUserMessageId: followupClientMessageId(followupRequestKey(oldDigest, projectId, threadId, requestId)),
  });
  const journal = (id: string, directory: string, status?: string) =>
    row('session_meta', { id, cwd: directory, source: 'vscode' }) +
    (status ? row('event_msg', { type: status, turn_id: `turn-${id}` }) : '');
  const complete = 'task_complete';
  const readyLog = path.join(log, 'rollout-ready.jsonl');
  const lockedLog = path.join(log, 'rollout-locked.jsonl');
  const imitationLog = path.join(log, 'rollout-imitation.jsonl');
  await Promise.all([
    writeFile(readyLog, journal('ready', cwd, complete)),
    writeFile(lockedLog, journal('locked', cwd, complete)),
    writeFile(path.join(log, 'rollout-lost-queue.jsonl'), journal('lost-queue', cwd, complete)),
    writeFile(path.join(log, 'rollout-interrupted-owner.jsonl'), journal('interrupted-owner', cwd, 'task_aborted')),
    writeFile(path.join(log, 'rollout-busy.jsonl'), journal('busy', cwd, 'task_started')),
    writeFile(path.join(log, 'rollout-unknown.jsonl'), journal('unknown', cwd)),
    writeFile(path.join(log, 'rollout-moved.jsonl'), journal('moved', path.join(shared, 'gone'), complete)),
    writeFile(path.join(log, 'rollout-private.jsonl'), journal('private', privateRoot, complete)),
    writeFile(path.join(log, 'rollout-provider.jsonl'), journal('provider', cwd, complete)),
    writeFile(path.join(log, 'rollout-approval.jsonl'), journal('approval', cwd, complete)),
  ]);

  async function start() {
    await stop?.();
    const port = await freePort();
    const child = spawn(process.execPath, ['--input-type=module', '-e', runner, '--', '--port', String(port),
      '--state-dir', state, '--codex-home', home, '--project', shared, '--private-stdio', record],
    { windowsHide: true, stdio: 'pipe' });
    const closed = new Promise<void>((resolve) => child.once('close', () => resolve()));
    const output = createInterface({ input: child.stdout });
    let stderr = '';
    child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });
    stop = async () => {
      if (child.exitCode === null && child.signalCode === null) child.stdin.end('quit\n');
      const force = setTimeout(() => child.kill(), 2000);
      try { await closed; } finally { clearTimeout(force); output.close(); }
    };
    await new Promise<void>((resolve, reject) => {
      child.once('error', reject);
      child.once('close', () => reject(new Error(stderr || 'Service exited before listening')));
      output.on('line', (line) => { if (line.includes('已监听')) resolve(); });
    });
    const command = (line: string, prefix: string) => new Promise<any>((resolve, reject) => {
      const receiving = (data: string) => {
        if (!data.startsWith(prefix)) return;
        clearTimeout(timer);
        output.off('line', receiving);
        resolve(JSON.parse(data));
      };
      const timer = setTimeout(() => {
        output.off('line', receiving);
        reject(new Error(`Missing private response for ${line}`));
      }, 2500);
      output.on('line', receiving);
      child.stdin.write(`${line}\n`);
    });
    function call(route: string, token: string | null = original, body?: object, extraHeaders: Record<string, string> = {}) {
      const payload = body && JSON.stringify(body);
      const headers: Record<string, string | number> = { ...extraHeaders };
      if (token) headers.Authorization = `Bearer ${token}`;
      if (payload) {
        headers['Content-Type'] = 'application/json';
        headers['Content-Length'] = Buffer.byteLength(payload);
      }
      return new Promise<{ status: number; data: any }>((resolve, reject) => {
        const req = request({ host: '127.0.0.1', port, path: route, method: payload ? 'POST' : 'GET', headers,
          ca: identity.cert, agent: false, checkServerIdentity: () => undefined }, (response) => {
          let data = '';
          response.setEncoding('utf8').on('data', (chunk) => { data += chunk; });
          response.on('end', () => {
            try { resolve({ status: response.statusCode!, data: JSON.parse(data) }); } catch (error) { reject(error); }
          });
        });
        req.setTimeout(4000, () => req.destroy(new Error('HTTP fixture timed out')));
        req.once('error', reject).end(payload);
      });
    }
    return { call, command };
  }

  let host = await start();
  const authorize = '/v2/device/authorize-followup';
  const optIn = { 'X-CloverTap-Followup-Queue': '1' };
  const statusOnly = { 'X-CloverTap-Followup-Queue-Status': '1' };
  const body = { requestId: randomUUID(), text: '  你好，Codex 🙂\n继续。  ' };
  const capability = ({ data }: Awaited<ReturnType<typeof host.call>>) => data.device.tools[0].capabilities;
  assert.equal(capability(await host.call('/v2/device')).followupPairing, true);
  assert.equal(capability(await host.call('/v2/sessions')).followup, undefined);
  assert.equal((await host.call(pathFor('ready'), null, body)).status, 401);
  assert.equal((await host.call(pathFor('ready'), original, body)).data.error, 'followup_not_authorized');
  assert.equal((await host.call(authorize, original, { code: 'broken' })).data.error, 'invalid_or_expired_followup_code');
  const firstPair = await host.command('pair', '{"v":1,');
  const second = (await host.call('/v2/pair', null, { code: firstPair.code })).data.token;
  const list = () => host.command('manage-phones {"id":"fixture","op":"list"}', '{"type":"manage-phones"');
  const [legacyPhone, otherPhone] = (await list()).data.phones;
  assert.notEqual(legacyPhone.id, otherPhone.id);
  assert.doesNotMatch(JSON.stringify([legacyPhone, otherPhone]), new RegExp([original, second, oldDigest].join("|")));
  const invite = await host.command('followup-pairing ' + JSON.stringify({ id: "fixture", phoneId: legacyPhone.id }),
    '{"type":"followup-pairing"');
  assert.equal(invite.status, 200);
  assert.match(invite.data.code, /^\d{6}$/);
  assert.ok(Date.parse(invite.data.expiresAt) > Date.now());
  assert.equal((await host.call(authorize, original, { code: invite.data.code })).data.authorized, true);
  assert.equal((await host.call(authorize, second, { code: invite.data.code })).status, 403);
  assert.equal(capability(await host.call('/v2/sessions')).followup, true);
  assert.equal(capability(await host.call('/v2/device', second)).followup, undefined);
  const manage = (op: string, value?: string) => host.command("manage-phones " +
    JSON.stringify({ id: "fixture", op, phoneId: otherPhone.id, value }), '{"type":"manage-phones"');
  assert.equal((await host.call("/manage-phones", second, { op: "list" })).status, 405);
  assert.equal((await manage("permission", "legacy")).status, 400);
  assert.equal((await manage("rename", "测试手机")).status, 200);
  assert.equal((await manage("permission", "text")).status, 200);
  assert.equal(capability(await host.call("/v2/device", second)).safeFollowup, true);
  assert.equal(capability(await host.call("/v2/device", original)).safeFollowup, undefined);
  host = await start();
  assert.equal((await list()).data.phones.find((phone: { id: string }) => phone.id === otherPhone.id).name, "测试手机");
  assert.equal(capability(await host.call("/v2/device", second)).safeFollowup, true);
  assert.equal((await manage("permission", "read")).status, 200);
  assert.equal(capability(await host.call("/v2/device", second)).followup, undefined);
  assert.equal((await host.call(pathFor("ready"), second, body)).data.error, "followup_not_authorized");
  const pending = await host.command("followup-pairing " + JSON.stringify({ id: "fixture", phoneId: otherPhone.id }),
    '{"type":"followup-pairing"');
  assert.equal((await manage("permission", "text")).status, 200);
  assert.equal((await host.call(authorize, second, { code: pending.data.code })).status, 403);
  assert.equal((await manage("remove")).status, 200);
  assert.equal((await host.call("/v2/device", second)).status, 401);
  host = await start();
  assert.equal((await host.call("/v2/device", second)).status, 401);
  assert.equal(capability(await host.call("/v2/device", original)).followup, true);

  for (const text of ['', ' \n ', '🙂'.repeat(2001), '\ud800']) {
    assert.equal((await host.call(pathFor('ready'), original, { ...body, text })).data.error, 'invalid_followup');
  }
  assert.equal((await host.call(pathFor('ready'), original, { ...body, requestId: 'broken' })).status, 400);
  assert.equal((await host.call(pathFor('ready'), original, { ...body, checkOnly: false })).status, 400);
  assert.equal((await host.call(pathFor('ready'), original, { ...body, checkOnly: true, extra: true })).status, 400);
  assert.equal((await host.call(pathFor('ready').replace('/codex/', '/opencode/'), original, body)).status, 404);
  assert.equal((await host.call(pathFor('ready', 'f'.repeat(24)), original, body)).status, 404);
  assert.equal((await host.call(pathFor('private'), original, body)).status, 404);
  assert.equal((await host.call(pathFor('busy'), original, body)).data.error, 'thread_busy');
  assert.equal((await host.call(pathFor('busy'), original, body, optIn)).data.error, 'thread_busy');
  assert.deepEqual(await host.call(pathFor('ready'), original, body, statusOnly),
    { status: 409, data: { error: 'followup_uncertain', ...correlation('ready', body.requestId) } });
  assert.equal((await host.call(pathFor('unknown'), original, body)).data.error, 'thread_state_unknown');
  assert.equal((await host.call(pathFor('moved'), original, body)).data.error, 'cwd_unavailable');

  const results = await Promise.all(Array.from({ length: 4 }, () => host.call(pathFor('ready'), original, body)));
  const accepted = { status: 202, data: { status: 'accepted', turnId: 'accepted-ready', ...correlation('ready', body.requestId) } };
  assert.deepEqual(results, Array(4).fill(accepted));
  assert.equal((await host.call(pathFor('ready'), original, { ...body, text: 'Another message' })).data.error, 'request_conflict');
  const uncertainBody = { requestId: randomUUID(), text: 'Simulated lost reply' };
  const uncertain = { status: 409, data: { error: 'followup_uncertain', ...correlation('ready', uncertainBody.requestId) } };
  assert.deepEqual(await host.call(pathFor('ready'), original, uncertainBody), uncertain);

  const executionCases = [
    { id: 'provider', status: 'failed', issue: 'execution_failed', assistantMessages: [] },
    { id: 'approval', status: 'completed', issue: 'interaction_required', assistantMessages: ['The real answer after denial'] },
  ];
  async function readTurn(route: string, turnId: string) {
    for (let attempt = 0; attempt < 60; attempt++) {
      const { data } = await host.call(route);
      const turn = data.turns?.find((item: { id: string }) => item.id === turnId);
      if (turn) return { ...data, turn };
      await delay(40);
    }
    throw new Error(`Missing ${turnId} at ${route}`);
  }
  const executionRequests = [];
  for (const { id, status, issue, assistantMessages } of executionCases) {
    const request = { requestId: randomUUID(), text: `Send to ${id}` };
    executionRequests.push(request);
    const writePath = pathFor(id);
    const route = writePath.replace(/\/followups$/, '');
    const turnId = `native-${id}`;
    const accepted = { status: 202, data: { status: 'accepted', turnId, ...correlation(id, request.requestId) } };
    assert.deepEqual(await host.call(writePath, original, request), accepted);
    const before = await readTurn(route, turnId);
    assert.equal(before.turn.status, 'completed');
    assert.equal(before.turn.followupIssue, undefined);
    await writeFile(`${record}.${id}`, '');
    const after = await readTurn(`${route}?after=${before.epoch}.${before.revision}`, turnId);
    assert.equal(after.reset, false);
    assert.equal(after.turn.status, status);
    assert.equal(after.turn.followupIssue, issue);
    assert.deepEqual(after.turn.messages.filter((message: { role: string }) => message.role === 'assistant')
      .map((message: { text: string }) => message.text), assistantMessages);
    assert.deepEqual(await host.call(writePath, original, request), accepted);
    assert.equal((await host.call(`${route}/activity`)).data.turns.at(-1).status, status);
    assert.equal((await host.call('/v2/sessions')).data.sessions
      .find((session: { id: string }) => session.id === id).status, status);
  }

  const legacyBody = { requestId: randomUUID(), text: 'Legacy follow-up' };
  assert.equal((await host.call(pathFor('locked'), original, legacyBody)).data.error, 'thread_busy');
  assert.equal((await host.call(pathFor('interrupted-owner'), original, legacyBody)).data.error, 'thread_busy');
  assert.equal((await host.call(pathFor('interrupted-owner'), original, body, optIn)).data.error, 'desktop_resume_required');
  const queueBody = { requestId: randomUUID(), text: 'Same wording as a desktop draft' };
  const queued = { status: 202, data: { status: 'queued', queuedSubmissionId: 'queue-locked', ...correlation('locked', queueBody.requestId) } };
  const queueResults = await Promise.all(Array.from({ length: 4 }, () => host.call(pathFor('locked'), original, queueBody, optIn)));
  assert.deepEqual(queueResults, Array(4).fill(queued));
  assert.equal((await host.call(pathFor('locked'), original, { ...queueBody, text: 'Edited draft' }, statusOnly)).data.error,
    'request_conflict');

  const lostQueueBody = { requestId: randomUUID(), text: 'Queue accepted before the host state disappeared' };
  assert.deepEqual(await host.call(pathFor('lost-queue'), original, lostQueueBody, optIn), {
    status: 202, data: { status: 'queued', queuedSubmissionId: 'queue-lost-queue', ...correlation('lost-queue', lostQueueBody.requestId) },
  });
  const lostQueueKey = followupRequestKey(oldDigest, projectId, 'lost-queue', lostQueueBody.requestId);
  await rm(path.join(state, 'followup-requests', `${lostQueueKey}.json`));
  const lostQueue = { status: 409, data: { error: 'followup_uncertain', ...correlation('lost-queue', lostQueueBody.requestId) } };
  assert.deepEqual(await host.call(pathFor('lost-queue'), original, lostQueueBody, { ...optIn, ...statusOnly }), lostQueue);

  await writeFile(readyLog, journal('ready', cwd, 'task_started'));
  host = await start();

  assert.equal(capability(await host.call('/v2/device')).followup, true);
  assert.equal((await host.call('/v2/sessions', second)).status, 401);
  assert.deepEqual(await host.call(pathFor('ready'), original, body), accepted);
  assert.deepEqual(await host.call(pathFor('ready'), original, uncertainBody), uncertain);
  assert.deepEqual(await host.call(pathFor('lost-queue'), original, lostQueueBody, statusOnly), lostQueue);
  assert.deepEqual(await host.call(pathFor('lost-queue'), original, { ...lostQueueBody, checkOnly: true }, optIn), lostQueue);
  assert.deepEqual(await host.call(pathFor('locked'), original, queueBody, statusOnly), queued);

  const nativeQueueTurn = (turnId: string, clientId: string) => row('event_msg', { type: 'task_started', turn_id: turnId }) +
    row('event_msg', { type: 'item_completed', turn_id: turnId, item: { type: 'UserMessage', id: `user-${turnId}`,
      client_id: clientId, content: [{ type: 'text', text: queueBody.text }] } });
  await appendFile(lockedLog, nativeQueueTurn('desktop-draft', randomUUID()));
  assert.deepEqual(await host.call(pathFor('locked'), original, queueBody, { ...optIn, ...statusOnly }), queued);

  const queueKey = followupRequestKey(oldDigest, projectId, 'locked', queueBody.requestId);
  const queueClientId = followupClientMessageId(queueKey);
  await writeFile(imitationLog, journal('locked', cwd, complete) +
    nativeQueueTurn('wrong-rollout', queueClientId).replaceAll('2026-12-03T00:00:00Z', '2026-12-03T00:05:00Z'));
  assert.deepEqual(await host.call(pathFor('locked'), original, queueBody, statusOnly),
    { status: 409, data: { error: 'followup_uncertain', ...correlation('locked', queueBody.requestId) } });
  await rm(imitationLog);
  const queueTurnId = 'owner-drained-the-queue';
  await appendFile(lockedLog, nativeQueueTurn(queueTurnId, queueClientId));
  const queueAccepted = { status: 202, data: { status: 'accepted', turnId: queueTurnId, ...correlation('locked', queueBody.requestId) } };
  assert.deepEqual(await host.call(pathFor('locked'), original, queueBody, statusOnly), queueAccepted);
  assert.deepEqual(await host.call(pathFor('locked'), original, queueBody, optIn), queueAccepted);
  const nativeDetails = (await host.call(pathFor('locked').replace(/\/followups$/, ''), original)).data;
  assert.deepEqual(nativeDetails.turns.slice(-2).map((turn: any) => [turn.messages[0].text, turn.messages[0].clientUserMessageId]),
    [[queueBody.text, undefined], [queueBody.text, queueAccepted.data.clientUserMessageId]]);
  for (const { id, status, issue } of executionCases) {
    const { turn } = await readTurn(pathFor(id).replace(/\/followups$/, ''), `native-${id}`);
    assert.equal(turn.status, status);
    assert.equal(turn.followupIssue, issue);
  }
  const recoveredId = 'after-a-lost-receipt';
  const pendingClientId = followupClientMessageId(followupRequestKey(oldDigest, projectId, 'ready', uncertainBody.requestId));
  await appendFile(readyLog, row('event_msg', { type: 'task_started', turn_id: recoveredId }) +
    row('event_msg', { type: 'item_completed', turn_id: recoveredId, item: { type: 'UserMessage', id: 'recorded-user',
      client_id: pendingClientId, content: [{ type: 'text', text: uncertainBody.text }] } }));
  const recovered = { status: 202, data: { status: 'accepted', turnId: recoveredId, ...correlation('ready', uncertainBody.requestId) } };
  assert.deepEqual(await host.call(pathFor('ready'), original, uncertainBody), recovered);
  assert.deepEqual(await host.call(pathFor('ready'), original, uncertainBody), recovered);
  assert.equal((await host.call('/v2/device/unbind', original, {})).status, 200);
  assert.equal((await host.call(pathFor('ready'), original, body)).status, 401);
  const calls = (await readFile(record, 'utf8')).trim().split('\n').map((line) => JSON.parse(line));
  assert.equal(calls.length, 9);
  assert.deepEqual(calls.slice(0, 2), [body, uncertainBody].map(({ text, requestId }) => ({
    threadId: 'ready', cwd: path.resolve(cwd), text, home, rolloutPath: readyLog, lastTurnId: 'turn-ready',
    clientUserMessageId: followupClientMessageId(followupRequestKey(oldDigest, projectId, 'ready', requestId)), allowQueue: false,
  })));
  assert.deepEqual(calls.slice(2, 4).map(({ text }) => text), executionRequests.map(({ text }) => text));
  assert.deepEqual(calls.slice(4).map(({ threadId, allowQueue }) => ({ threadId, allowQueue })), [
    { threadId: 'locked', allowQueue: false },
    { threadId: 'interrupted-owner', allowQueue: false },
    { threadId: 'interrupted-owner', allowQueue: true },
    { threadId: 'locked', allowQueue: true },
    { threadId: 'lost-queue', allowQueue: true },
  ]);
  assert.deepEqual(calls[7], { threadId: 'locked', cwd: path.resolve(cwd), text: queueBody.text, home, rolloutPath: lockedLog,
    lastTurnId: 'turn-locked', clientUserMessageId: queueClientId, allowQueue: true });
});
