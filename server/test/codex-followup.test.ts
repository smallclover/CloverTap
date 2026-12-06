import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import type { TestContext } from 'node:test';
import { setTimeout as pause } from 'node:timers/promises';
import { CodexFollowupError, followUpCodexThread } from '../codex-followup.ts';

const fixture = `
const { appendFileSync, writeFileSync } = require('node:fs');
const { createInterface } = require('node:readline');
const home = process.env.CODEX_HOME;
const rollout = process.env.CLOVER_FIXTURE_ROLLOUT;
const trace = process.env.CLOVER_FIXTURE_TRACE;
const scenario = process.env.CLOVER_FIXTURE_SCENARIO;
const thread = { id: 'same-thread', cwd: process.cwd(), path: rollout, ephemeral: false, parentThreadId: null };
const send = message => console.log(JSON.stringify(message));
let interactionId;
let rejectedResume = false;
let sampled = false;
createInterface({ input: process.stdin }).on('line', line => {
  const { id, method, params, result } = JSON.parse(line);
  if (!method && (interactionId === undefined || id !== interactionId)) return;
  appendFileSync(trace, JSON.stringify({method, params, result}) + '\\n');
  const reply = result => send({ id, result });
  const notify = (method, content) => send({ method, params: { threadId: thread.id, ...content } });
  switch (method) {
    case 'initialize': return reply({ userAgent: 'Codex Desktop/0.173.0-alpha.4.1 (Windows)', codexHome: home, platformOs: 'windows' });
    case 'thread/read': return reply({ thread: { ...thread, status: { type: 'notLoaded' } } });
    case 'thread/turns/list': return reply({ data: [{ id: 'prior-turn',
      status: ({
        'owner-active': rejectedResume ? 'inProgress' : 'completed',
        'owner-active-during-sample': sampled && params.threadId === thread.id ? 'inProgress' : 'completed',
        'owner-running': 'inProgress',
        'owner-interrupted': 'interrupted', 'owner-failed': 'failed',
        'unowned-interrupted': 'interrupted', 'unowned-failed': 'failed',
      })[scenario] ?? 'completed' }] });
    case 'thread/goal/get': return reply({ goal: null });
    case 'thread/queue/list': return reply({ data: rejectedResume && scenario === 'owner-queue-full' ? [{ id: 'another-item' }] : [] });
    case 'thread/sample':
      sampled = true;
      if (scenario === 'owner-provider') {
        return send({ id, error: { code: -32600, message: 'provider rate limit' } });
      }
      if (scenario === 'sample-unsupported') {
        return send({ id, error: { code: -32601, message: 'method not found' } });
      }
      return reply({ sourceTurnId: 'prior-turn', text: scenario === 'tool-attempt' ? null : '纯文字答复' });
    case 'thread/inject_items': return reply({});
    case 'thread/fork': {
      const forkPath = rollout.replace('rollout-fixture.jsonl', 'rollout-fork.jsonl');
      writeFileSync(forkPath, '');
      return reply({ thread: { ...thread, id: scenario === 'owner-source-id' ? thread.id.toUpperCase() : 'disposable-fork',
        cwd: scenario === 'owner-other-cwd' ? home : thread.cwd, path: scenario === 'owner-source-path' ? rollout : forkPath,
        status: { type: 'idle' }, forkedFromId: scenario === 'owner-other-lineage' ? 'another-thread' : thread.id,
        threadSource: scenario === 'owner-unmarked-fork' ? null : 'clovertap_text_sample' },
        approvalPolicy: 'never', sandbox: { type: 'readOnly', networkAccess: scenario === 'owner-unsafe-fork' } });
    }
    case 'thread/archive': return reply(scenario === 'owner-archive-failed' ? null : {});
    case 'thread/delete':
      if (scenario === 'owner-delete-unsupported') return send({ id, error: { code: -32601, message: 'method not found' } });
      return reply({});
    case 'thread/resume': {
      if (scenario === 'busy' || scenario.startsWith('owner-')) {
        rejectedResume = true;
        return send({ id, error: { code: -32600, message: 'thread already has an active writer' } });
      }
      if (scenario === 'lock-contention') return send({ id, error: { code: -32600, message: 'coordination lock' } });
      return reply({ thread: { ...thread, status: { type: 'idle' } }, cwd: thread.cwd, model: 'fixture-model',
        ...(scenario === 'saved-plan' ? { collaborationMode: { mode: 'plan',
          settings: { model: 'saved-model', reasoning_effort: 'high' } } } : {}) });
    }
    case 'thread/queue/add': {
      if (scenario === 'disconnect' || scenario === 'owner-disconnect') return process.exit(1);
      return reply({ queuedSubmission: { id: 'queued-item', clientUserMessageId: params.clientUserMessageId } });
    }
    case 'command/exec': return reply({ exitCode: 0, stdout: 'CLOVERTAP_COMMAND_READY' });
    case 'turn/start':
    case 'thread/queue/start': {
      if (scenario === 'race') return send({ id, error: { code: -32600, message: 'thread already has an active or pending turn' } });
      const turn = {id:'new-native-turn', status:'inProgress'};
      reply({turn});
      notify('turn/started',{turn});
      if (scenario === 'failed') {
        notify('error', { turnId: 'unrelated-turn', willRetry: false });
        notify('error', { turnId: turn.id, willRetry: true });
        setTimeout(() => {
          notify('error', { turnId: turn.id, willRetry: false });
          appendFileSync(rollout, JSON.stringify({ type: 'event_msg', payload: {type:'task_complete', turn_id:turn.id} }) + '\\n');
          notify('turn/completed',{turn:{...turn,status:'failed'}});
        }, 30);
        return;
      }
      setTimeout(() => {
        interactionId = 800;
        send({ id: interactionId, method: 'item/commandExecution/requestApproval', params: { threadId: thread.id, turnId: turn.id } });
      }, 25);
      return;
    }
    case 'thread/queue/delete': return reply({ deleted: true });
    default: {
      if (interactionId === undefined || id !== interactionId) return;
      appendFileSync(rollout, JSON.stringify({ type: 'event_msg', payload: {type:'task_complete', turn_id:'new-native-turn'} }) + '\\n');
      return notify('turn/completed', { turn: { id: 'new-native-turn', status: 'completed' } });
    }
  }
});
`;

async function withCodex(t: TestContext, scenario: string,
  run: (input: Parameters<typeof followUpCodexThread>[0], trace: string) => Promise<void>) {
  const scratch = await mkdtemp(path.join(tmpdir(), 'clovertap-codex-followup-'));
  const cwd = path.join(scratch, 'project');
  const home = path.join(scratch, 'codex');
  const rolloutPath = path.join(home, 'sessions', 'rollout-fixture.jsonl');
  await Promise.all([mkdir(cwd), mkdir(path.dirname(rolloutPath), { recursive: true }),
    mkdir(path.join(home, 'thread-writer-locks'), { recursive: true })]);
  const trace = path.join(scratch, 'protocol.jsonl');
  await Promise.all([writeFile(path.join(cwd, 'app-server'), fixture), writeFile(trace, ''),
    writeFile(path.join(home, 'thread-writer-locks', 'same-thread.lock'), ''),
    writeFile(rolloutPath, `${JSON.stringify({ type: 'session_meta', payload: { id: 'same-thread', cwd } })}\n`)]);
  t.mock.method(console, 'warn', () => {});
  const keys = { CODEX_EXECUTABLE: process.execPath, CLOVER_FIXTURE_ROLLOUT: rolloutPath,
    CLOVER_FIXTURE_TRACE: trace, CLOVER_FIXTURE_SCENARIO: scenario };
  const prior = Object.fromEntries(Object.keys(keys).map(key => [key, process.env[key]]));
  Object.assign(process.env, keys);
  try { await run({ home, cwd, threadId: 'same-thread', rolloutPath, lastTurnId: 'prior-turn', text: '原会话的普通文本\n第二行' }, trace); }
  finally {
    for (const [key, value] of Object.entries(prior)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
    await rm(scratch, { recursive: true, force: true, maxRetries: 15, retryDelay: 50 });
  }
}

const protocolRows = async (trace: string) => (await readFile(trace, 'utf8')).split('\n').filter(Boolean).map(line => JSON.parse(line));
const rejection = (code: string, uncertain = false) => (error: unknown) => error instanceof CodexFollowupError &&
  error.code === code && error.uncertain === uncertain;

test('scoped follow-ups persist only a text pair and never start a tool-capable turn', async (t) => {
  for (const scenario of ['normal', 'busy', 'tool-attempt', 'revoked', 'sample-unsupported']) {
    await withCodex(t, scenario, async (input, trace) => {
      let checks = 0;
      const result = followUpCodexThread({ ...input, remote: true, allowQueue: true,
        canStart: () => scenario !== 'revoked' || ++checks === 1 });
      if (scenario === 'normal') assert.deepEqual(await result, { turnId: 'prior-turn' });
      else await assert.rejects(result, rejection({
        busy: 'session_busy', revoked: 'unauthorized', 'tool-attempt': 'remote_text_only',
        'sample-unsupported': 'remote_protocol_unavailable',
      }[scenario]!));
      const rows = await protocolRows(trace);
      assert.equal(rows.some(r => ['turn/start', 'turn/steer', 'thread/queue/add', 'thread/queue/start',
        'mcpServer/tool/call', 'thread/shellCommand'].includes(r.method)), false);
      const written = rows.filter(r => r.method === 'thread/inject_items');
      assert.equal(written.length, scenario === 'normal' ? 1 : 0);
      if (scenario === 'normal') {
        assert.deepEqual(rows.find(r => r.method === 'thread/sample').params,
          { threadId: input.threadId, expectedTurnId: 'prior-turn', prompt: input.text, disableMcp: true });
        assert.deepEqual(written[0].params.items.map((item: any) => [item.type, item.role, item.content]), [
          ['message', 'user', [{ type: 'input_text', text: input.text }]],
          ['message', 'assistant', [{ type: 'output_text', text: '纯文字答复' }]],
        ]);
      }
    });
  }
});

test('scoped follow-ups sample a disposable fork when the original writer remains loaded', async (t) => {
  const invalidForks = ['owner-source-path', 'owner-source-id', 'owner-unmarked-fork', 'owner-other-cwd', 'owner-other-lineage'];
  for (const scenario of ['owner-idle', 'owner-active', 'owner-active-during-sample', 'owner-provider',
    'owner-revoked', 'owner-unsafe-fork', ...invalidForks,
    'owner-delete-unsupported', 'owner-archive-failed', 'owner-storage-failed']) {
    await withCodex(t, scenario, async (input, trace) => {
      const clientUserMessageId = '90b10787-36bb-4421-9cc2-14bdaa159a21';
      const before = await readFile(input.rolloutPath!, 'utf8');
      const persisted: unknown[] = [];
      let checks = 0;
      const run = followUpCodexThread({
        ...input, remote: true, allowQueue: true, clientUserMessageId,
        remoteContext: [{ text: '上次提问', answer: '上次答复' }],
        canStart: () => scenario !== 'owner-revoked' || ++checks < 4,
        persistRemoteExchange: exchange => {
          persisted.push(exchange);
          if (scenario === 'owner-storage-failed') throw new Error('receipt confirmation lost');
        },
      });
      if (scenario === 'owner-idle' || scenario === 'owner-delete-unsupported') {
        assert.deepEqual(await run, { turnId: 'prior-turn' });
      } else {
        await assert.rejects(run, rejection(invalidForks.includes(scenario) ? 'remote_protocol_unavailable' : {
          'owner-active': 'session_busy', 'owner-active-during-sample': 'session_busy',
          'owner-provider': 'remote_provider_unavailable', 'owner-unsafe-fork': 'remote_protocol_unavailable',
          'owner-archive-failed': 'remote_protocol_unavailable',
          'owner-revoked': 'unauthorized', 'owner-storage-failed': 'outcome_unknown',
        }[scenario]!, scenario === 'owner-storage-failed'));
      }
      const rows = await protocolRows(trace);
      assert.equal(rows.some(r => ['thread/inject_items', 'turn/start', 'turn/steer', 'thread/queue/add',
        'thread/queue/start', 'mcpServer/tool/call', 'thread/shellCommand'].includes(r.method)), false);
      assert.equal(await readFile(input.rolloutPath!, 'utf8'), before);
      if (scenario === 'owner-active') {
        assert.equal(rows.some(row => row.method === 'thread/fork'), false);
      } else {
        assert.deepEqual(rows.find(row => row.method === 'thread/fork').params, {
          threadId: input.threadId, lastTurnId: 'prior-turn', ephemeral: false, excludeTurns: true, approvalPolicy: 'never',
          sandbox: 'read-only', threadSource: 'clovertap_text_sample', config: { web_search: 'disabled' },
        });
        const sample = rows.find(row => row.method === 'thread/sample')?.params;
        const unverified = invalidForks.includes(scenario);
        if (unverified || scenario === 'owner-unsafe-fork') {
          assert.equal(sample, undefined);
        } else {
          assert.equal(sample.threadId, 'disposable-fork');
          assert.equal(sample.disableMcp, true);
          assert.match(sample.prompt, /上次答复/);
        }
        const archive = rows.findIndex(row => row.method === 'thread/archive');
        const deletion = rows.findIndex(row => row.method === 'thread/delete');
        if (unverified) {
          assert.equal(archive, -1);
          assert.equal(deletion, -1);
        } else {
          assert.deepEqual(rows[archive].params, { threadId: 'disposable-fork' });
          if (scenario === 'owner-archive-failed') assert.equal(deletion, -1);
          else {
            assert.ok(deletion > archive);
            assert.deepEqual(rows[deletion].params, { threadId: 'disposable-fork' });
          }
        }
      }
      assert.deepEqual(persisted, ['owner-idle', 'owner-delete-unsupported', 'owner-storage-failed'].includes(scenario)
        ? [{ turnId: 'prior-turn', clientUserMessageId, text: input.text, answer: '纯文字答复' }] : []);
    });
  }
});

test('Codex starts a guarded native turn and drains an interactive refusal through the journal', async (t) => {
  await withCodex(t, 'normal', async (input, trace) => {
    const states: unknown[] = [];
    assert.deepEqual(await followUpCodexThread({ ...input, onState: state => states.push(state) }), { turnId: 'new-native-turn' });
    for (let attempt = 0; attempt < 30; attempt++) {
      if ((await readFile(input.rolloutPath!, 'utf8')).includes('new-native-turn')) break;
      await pause(20);
    }
    assert.match(await readFile(input.rolloutPath!, 'utf8'), /task_complete/);
    const request = await protocolRows(trace);
    assert.deepEqual(request.find(row => row.method === 'thread/queue/add').params.input, [{ type: 'text', text: input.text, text_elements: [] }]);
    assert.deepEqual(request.find(row => row.method === 'thread/queue/start').params,
      { threadId: 'same-thread', queuedSubmissionId: 'queued-item' });
    assert.equal(request.some(row => row.method === 'thread/start' || row.method === 'thread/fork' || row.method === 'turn/steer'), false);
    assert.ok(request.some(row => row.result?.decision === 'decline'));
    assert.deepEqual(states, [{ turnId: 'new-native-turn', code: 'interaction_required' }]);
  });
});

test('a background native mobile task identifies the client that received an interactive request', async (t) => {
  await withCodex(t, 'normal', async (input, trace) => {
    const states: unknown[] = [];
    assert.deepEqual(await followUpCodexThread({ ...input, nativeTask: true, allowQueue: true,
      onState: state => states.push(state) }), { turnId: 'new-native-turn' });
    for (let attempt = 0; attempt < 30 && !states.length; attempt++) await pause(20);
    assert.deepEqual(states, [{ turnId: 'new-native-turn', code: 'background_interaction_required' }]);
    const requests = await protocolRows(trace);
    assert.equal(requests.some(row => row.method === 'thread/sample' || row.method === 'thread/fork'), false);
    assert.ok(requests.some(row => row.result?.decision === 'decline'));
  });
});

test('Codex refuses an owned thread, a changed predecessor, and revoked permission before dispatch', async (t) => {
  await withCodex(t, 'busy', async (input, trace) => {
    await assert.rejects(followUpCodexThread(input), rejection('session_busy'));
    await assert.rejects(followUpCodexThread({ ...input, lastTurnId: 'not-the-predecessor' }), rejection('session_busy'));
    assert.equal((await protocolRows(trace)).some(row => row.method?.startsWith('thread/queue/add')), false);
  });
  await withCodex(t, 'normal', async (input, trace) => {
    await assert.rejects(followUpCodexThread({ ...input, canStart: () => false }), rejection('unauthorized'));
    assert.equal((await protocolRows(trace)).some(row => row.method === 'thread/queue/add'), false);
  });
});

test('Codex queues an authorized follow-up for the existing idle owner without reporting a turn', async (t) => {
  await withCodex(t, 'busy', async (input, trace) => {
    const clientUserMessageId = 'mobile-client-message';
    assert.deepEqual(await followUpCodexThread({ ...input, allowQueue: true, clientUserMessageId, canStart: () => true }),
      { queuedSubmissionId: 'queued-item' });
    const rows = await protocolRows(trace);
    assert.deepEqual(rows.filter(row => row.method === 'thread/queue/add').map(row => row.params), [{
      threadId: input.threadId, clientUserMessageId, input: [{ type: 'text', text: input.text, text_elements: [] }],
    }]);
    assert.equal(rows.some(row => ['thread/queue/start', 'turn/start', 'turn/steer'].includes(row.method)), false);
  });
});

test('Codex only queues for a verified owner after checking idle state and desktop authorization again', async (t) => {
  for (const scenario of ['owner-active', 'owner-queue-full', 'lock-contention']) {
    await withCodex(t, scenario, async (input, trace) => {
      await assert.rejects(followUpCodexThread({ ...input, allowQueue: true }), rejection('session_busy'));
      assert.equal((await protocolRows(trace)).some(row => row.method === 'thread/queue/add'), false);
    });
  }
  await withCodex(t, 'busy', async (input, trace) => {
    await assert.rejects(followUpCodexThread({ ...input, allowQueue: true, canStart: () => false }), rejection('unauthorized'));
    assert.equal((await protocolRows(trace)).some(row => row.method === 'thread/queue/add'), false);
  });
});

test('Codex removes its queued item if the phone is downgraded during the owner queue request', async (t) => {
  await withCodex(t, 'busy', async (input, trace) => {
    await assert.rejects(followUpCodexThread({ ...input, allowQueue: true, canStart: () => true,
      stillAuthorized: () => false }), rejection('unauthorized'));
    const queued = (await protocolRows(trace)).filter(row => row.method?.startsWith('thread/queue/'));
    assert.deepEqual(queued.map(row => row.method), ['thread/queue/list', 'thread/queue/list', 'thread/queue/add', 'thread/queue/delete']);
    assert.deepEqual(queued.at(-1)?.params, { threadId: input.threadId, queuedSubmissionId: 'queued-item' });
  });
});

test('Codex does not retry an owner queue write after disconnect', async (t) => {
  await withCodex(t, 'owner-disconnect', async (input, trace) => {
    await assert.rejects(followUpCodexThread({ ...input, allowQueue: true }), rejection('outcome_unknown', true));
    assert.equal((await protocolRows(trace)).filter(row => row.method === 'thread/queue/add').length, 1);
  });
});

test('Codex checks the preceding outcome before queueing for a desktop owner', async (t) => {
  for (const status of ['interrupted', 'failed']) {
    await withCodex(t, `owner-${status}`, async (input, trace) => {
      await assert.rejects(followUpCodexThread({ ...input, allowQueue: true }), rejection('desktop_resume_required'));
      assert.equal((await protocolRows(trace)).some(row => row.method === 'thread/queue/add'), false);
    });
    await withCodex(t, `unowned-${status}`, async (input, trace) => {
      const states: unknown[] = [];
      assert.deepEqual(await followUpCodexThread({ ...input, allowQueue: true, onState: state => states.push(state) }),
        { turnId: 'new-native-turn' });
      for (let attempt = 0; attempt < 30; attempt++) {
        if ((await readFile(input.rolloutPath!, 'utf8')).includes('new-native-turn')) break;
        await pause(20);
      }
      assert.deepEqual(states, [{ turnId: 'new-native-turn', code: 'interaction_required' }]);
      assert.equal((await protocolRows(trace)).filter(row => row.method === 'thread/queue/add').length, 1);
    });
  }
});

test('Codex removes this message if a pending turn wins the idle race', async (t) => {
  await withCodex(t, 'race', async (input, trace) => {
    await assert.rejects(followUpCodexThread(input), rejection('session_busy'));
    assert.deepEqual((await protocolRows(trace)).find(row => row.method === 'thread/queue/delete').params,
      { threadId: 'same-thread', queuedSubmissionId: 'queued-item' });
  });
});

test('Codex disconnect after attempted dispatch leaves an unknown outcome', async (t) => {
  await withCodex(t, 'disconnect', async (input, trace) => {
    await assert.rejects(followUpCodexThread(input), rejection('outcome_unknown', true));
    assert.equal((await protocolRows(trace)).filter(row => row.method === 'thread/queue/add').length, 1);
  });
});

test('Codex reports a fatal native error for the accepted turn once', async (t) => {
  await withCodex(t, 'failed', async (input) => {
    const states: unknown[] = [];
    assert.deepEqual(await followUpCodexThread({ ...input, onState: state => states.push(state) }), { turnId: 'new-native-turn' });
    for (let attempt = 0; attempt < 30; attempt++) {
      if ((await readFile(input.rolloutPath!, 'utf8')).includes('new-native-turn')) break;
      await pause(20);
    }
    assert.match(await readFile(input.rolloutPath!, 'utf8'), /task_complete/);
    assert.deepEqual(states, [{ turnId: 'new-native-turn', code: 'execution_failed' }]);
  });
});

test('automatic admission runs the interactive turn with only a verified saved plan', async (t) => {
  for (const scenario of ['saved-plan', 'normal']) {
    await withCodex(t, scenario, async (input, trace) => {
      let resolve: () => void;
      const completed = new Promise<void>(done => { resolve = done; });
      await followUpCodexThread({ ...input, nativeTask: true, allowQueue: true, interaction: {
        plan: false, automatic: true, show: () => false, resolved: () => resolve(),
      } });
      await completed;
      const rows = await protocolRows(trace);
      const started = rows.filter(row => row.method === 'turn/start');
      assert.equal(started.length, 1);
      assert.equal(rows.filter(row => row.method === 'thread/queue/add').length, 0);
      assert.deepEqual(started[0].params.collaborationMode, scenario === 'saved-plan' ? {
        mode: 'plan', settings: { model: 'saved-model', reasoning_effort: 'high', developer_instructions: null },
      } : undefined);
      await pause(70);
    });
  }
});

test('automatic admission sends one guarded queue item to the desktop owner', async (t) => {
  for (const scenario of ['owner-idle', 'owner-running']) {
    await withCodex(t, scenario, async (input, trace) => {
      const queueBehindTurn = scenario === 'owner-running';
      const result = await followUpCodexThread({ ...input, nativeTask: true, allowQueue: true, queueBehindTurn,
        ...(!queueBehindTurn ? { interaction: { plan: false, automatic: true, show: () => false,
          resolved: () => {} } } : {}),
      });
      assert.deepEqual(result, { queuedSubmissionId: 'queued-item' });
      const rows = await protocolRows(trace);
      assert.equal(rows.filter(row => row.method === 'thread/queue/add').length, 1);
      assert.equal(rows.some(row => row.method === 'turn/start' || row.method === 'thread/queue/start'), false);
    });
  }
});
