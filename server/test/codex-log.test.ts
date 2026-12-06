import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { appendFile, mkdir, mkdtemp, rename, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { LocalSessions } from '../codex-log.ts';
import { followupClientMessageId } from '../followup-requests.ts';
import { historyScope, RemoteHistory } from '../remote-history.ts';

const now = '2026-12-02T10:00:00Z';
const record = (type: string, payload: object) => JSON.stringify({ type, timestamp: now, payload }) + '\n';
const event = (type: string, turnId: string, rest = {}) => record('event_msg', { type, turn_id: turnId, ...rest });
const message = (turnId: string, id: string, text: string, phase = 'final_answer') =>
  event('item_completed', turnId, { item: { id, type: 'AgentMessage', phase, content: [{ type: 'Text', text }] } });
const userMessage = (turnId: string) => event('item_completed', turnId, { item: { id: 'request', type: 'UserMessage', content: [
  { type: 'text', text: '演示问题' }, { type: 'text', text: '<environment_context>hidden</environment_context>' },
  { type: 'local_image', path: 'secret-path' },
] } });

test('indexes mobile text exchanges from the native journal, including repeated questions and receipt recovery', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'monitor-mobile-exchange-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const dir = path.join(home, 'sessions'), client = randomUUID();
  const log = path.join(dir, 'rollout-mobile.jsonl');
  await mkdir(dir);
  const question = record('response_item', { type: 'message', id: `clover-remote-q-${client}`, role: 'user',
    content: [{ type: 'input_text', text: '演示问题' }] });
  await writeFile(log, record('session_meta', { id: 'mobile', cwd: home }) + event('task_started', 'prior-turn') +
    userMessage('prior-turn') + event('task_complete', 'prior-turn') + question);
  const sessions = new LocalSessions(home, [home]);
  await sessions.refresh();
  const before = sessions.detail('mobile')!;
  assert.equal(before.turns[0].messages[1].clientUserMessageId, client);
  const session = sessions.session(sessions.list()[0].projectId!, 'mobile')!;
  const digest = createHash('sha256').update('演示问题').digest('hex');
  assert.equal(session.followupTurn(client, digest), undefined);
  await appendFile(log, record('response_item', { type: 'message', id: `clover-remote-a-${client}`, role: 'assistant',
    content: [{ type: 'output_text', text: '答复' }] }));
  await sessions.refresh();
  const after = sessions.detail('mobile', `${before.epoch}.${before.revision}`)!;
  assert.deepEqual(after.turns[0].messages.map(m => m.text), ['演示问题', '演示问题', '答复']);
  assert.deepEqual(after.turns[0].messages.map(m => m.clientUserMessageId), [undefined, client, undefined]);
  assert.equal(session.followupTurn(client, digest), 'prior-turn');
});

test('indexes distinct native client IDs without merging repeated text within one turn', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'monitor-native-client-ids-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const dir = path.join(home, 'sessions');
  const log = path.join(dir, 'rollout-native-client-ids.jsonl');
  const first = followupClientMessageId('a'.repeat(64));
  const second = followupClientMessageId('b'.repeat(64));
  const userItem = (id: string, client_id?: string) => event('item_completed', 'turn', {
    item: { type: 'UserMessage', id, client_id, content: [{ type: 'text', text: '同一个问题' }] },
  });
  await mkdir(dir);
  await writeFile(log, record('session_meta', { id: 'native', cwd: home }) +
    event('task_started', 'turn') + userItem('first-native'));
  const sessions = new LocalSessions(home, [home]);
  await sessions.refresh();
  const before = sessions.detail('native')!;
  assert.equal(before.turns[0].messages[0].clientUserMessageId, undefined);
  await appendFile(log, event('user_message', 'turn', { message: '同一个问题', client_id: first }) +
    event('user_message', 'turn', { message: '同一个问题', client_id: second }) + userItem('second-native', second));
  await sessions.refresh();
  const after = sessions.detail('native', `${before.epoch}.${before.revision}`)!;
  assert.deepEqual(after.turns[0].messages.map(m => [m.id, m.text, m.clientUserMessageId]), [
    ['first-native', '同一个问题', first], ['second-native', '同一个问题', second],
  ]);
});

test('reloads a desktop-held exchange once, restores its receipt and hides archived sample sources', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'clover-held-history-'));
  const dir = path.join(home, 'sessions');
  const state = path.join(home, 'state');
  const file = path.join(dir, 'rollout-visible.jsonl');
  const clientUserMessageId = randomUUID();
  await mkdir(dir);
  await writeFile(file, record('session_meta', {id: 'visible', cwd: home}) + event('task_complete', 't1'));
  await writeFile(path.join(dir, 'rollout-scratch.jsonl'), record('session_meta', {
    id: 'private-fork', cwd: home, thread_source: 'clovertap_text_sample'
  }) + event('task_complete', 't1'));
  let history = new RemoteHistory(state);
  t.after(async () => { history.close(); await rm(home, { recursive: true, force: true }); });
  const first = new LocalSessions(home, [home]);
  first.remoteHistory = history;
  await first.refresh();
  const [{ projectId }] = first.list();
  const scope = historyScope(projectId!, 'visible', file);
  const exchange = { turnId: 't1', clientUserMessageId, text: '你好', answer: '收到了' };
  const before = first.detail('visible')!;
  history.save(scope, exchange);
  history.save(scope, exchange);
  assert.throws(() => history.save(scope, { ...exchange, answer: '冲突' }));
  history.save(historyScope(projectId!, 'visible', file + '.other'), { ...exchange, text: 'another scope' });
  await first.refresh();
  assert.deepEqual(first.detail('visible', `${before.epoch}.${before.revision}`)!.turns[0].messages.map(m => m.text), ['你好', '收到了']);
  history.close();
  history = new RemoteHistory(state);
  const reopened = new LocalSessions(home, [home]);
  reopened.remoteHistory = history;
  await reopened.refresh();
  assert.deepEqual(reopened.list().map(s => s.id), ['visible']);
  const session = reopened.session(projectId!, 'visible')!;
  assert.equal(session.followupTurn(clientUserMessageId, createHash('sha256').update('你好').digest('hex')), 't1');
  assert.deepEqual(session.turns[0].messages.map(m => m.text), ['你好', '收到了']);
  assert.deepEqual(session.turns[0].messages.map(m => m.clientUserMessageId), [clientUserMessageId, undefined]);
  const replacement = path.join(dir, 'rollout-replacement.jsonl');
  await writeFile(replacement, record('session_meta', { id: 'visible', cwd: home }) +
    event('task_complete', 't2').replace(now, '2026-12-02T11:00:00Z'));
  // A later CloverTap reply in the older file must not replace the newer native source.
  await reopened.refresh([file, replacement]);
  assert.equal(reopened.session(projectId!, 'visible')?.file, replacement);
  assert.equal(reopened.detail('visible')!.turns[0].messages.length, 0);
});

test('projects only public journal items, resumes after a partial line, pages and resets after log replacement', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'monitor-log-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const root = path.join(home, 'my-project');
  const directory = path.join(home, 'sessions', '2026', '12', '02');
  await Promise.all([mkdir(directory, { recursive: true }), mkdir(root), mkdir(`${root}-sibling`)]);
  const junction = path.join(root, 'private-junction');
  await symlink(`${root}-sibling`, junction, process.platform === 'win32' ? 'junction' : 'dir');
  const a = path.join(directory, 'rollout-demo-a.jsonl');
  const b = path.join(directory, 'rollout-demo-b.jsonl');
  const hidden = path.join(directory, 'rollout-demo-hidden.jsonl');
  const meta = (id: string, cwd = root, source: unknown = 'vscode') => record('session_meta', { id, cwd, source });
  await writeFile(a, meta('demo-a') + Array.from({ length: 14 }, (_, i) =>
    event('task_started', `a-${i}`) + message(`a-${i}`, 'visible', '演示回复') + event('task_complete', `a-${i}`)).join('') +
    event('task_started', 'offline-demo') + userMessage('offline-demo') +
    record('response_item', { type: 'message', role: 'developer', content: [{ text: 'hidden' }] }) +
    event('item_completed', 'offline-demo', { item: { type: 'Reasoning', content: [{ type: 'Text', text: 'hidden' }] } }) +
    event('item_completed', 'offline-demo', { item: { type: 'CommandExecution', command: 'hidden' } }));
  await writeFile(b, meta('demo-b') + event('task_started', 'b-1') + event('item_completed', 'b-1', {
    item: { id: 'visible', type: 'AgentMessage', content: [{ type: 'Text', text: '单独的会话' }] },
  }) +
    event('turn_aborted', 'b-1', { reason: 'interrupted' }));
  await writeFile(hidden, meta('hidden', `${root}-sibling`) + message('private', 'visible', 'hidden'));
  await writeFile(path.join(directory, 'rollout-junction.jsonl'), meta('hidden-junction', junction) + message('private', 'visible', 'hidden'));
  await writeFile(path.join(directory, 'rollout-child.jsonl'), meta('hidden-child', root, { subagent: 'review' }));
  await writeFile(path.join(home, 'session_index.jsonl'), JSON.stringify({ id: 'demo-a', thread_name: '未命名会话' }) + '\n');

  const sessions = new LocalSessions(home, [root]);
  await sessions.refresh();
  assert.deepEqual(sessions.list().map(({ id, status }) => [id, status]), [['demo-a', 'lastRunning'], ['demo-b', 'interrupted']]);
  assert.deepEqual(sessions.list().map(row => [row.title, row.titleKind]),
    [['未命名会话', undefined], ['未命名会话', 'untitled']]);
  assert.equal(sessions.detail('demo-b')?.turns[0].messages[0].text, '单独的会话');
  assert.equal(sessions.detail('demo-b')?.turns[0].messages[0].phase, 'final');
  const start = sessions.detail('demo-a')!;
  assert.equal(start.turns.length, 12);
  assert.equal(start.hasEarlier, true);
  assert.equal(sessions.detail('demo-a', undefined, start.turns[0].id)?.turns.length, 3);
  assert.equal(start.turns.at(-1)?.messages[0].text, '演示问题');
  assert.doesNotMatch(JSON.stringify(start), /hidden|secret-path/);

  const cursor = `${start.epoch}.${start.revision}`;
  const final = Buffer.from(message('offline-demo', 'final', '补同步\n\n```js\nconsole.log("演示");\n```'));
  const mid = final.indexOf(Buffer.from('补')) + 1;
  await appendFile(a, final.subarray(0, mid));
  await sessions.refresh();
  assert.equal(sessions.detail('demo-a', cursor)?.turns.length, 0);
  await appendFile(a, final.subarray(mid));
  await appendFile(a, event('turn_failed', 'offline-demo'));
  await sessions.refresh();
  const delta = sessions.detail('demo-a', cursor)!;
  assert.equal(delta.reset, false);
  assert.equal(delta.turns[0].status, 'failed');
  assert.deepEqual(delta.turns[0].messages.map((item) => item.id), ['request', 'final']);
  assert.match(delta.turns[0].messages[1].text, /补同步/);
  assert.deepEqual(sessions.detail('demo-a', `${delta.epoch}.${delta.revision}`)?.turns, []);

  await rename(a, path.join(directory, 'retired.jsonl'));
  await writeFile(a, meta('demo-a') + event('task_started', 'replacement') + event('task_complete', 'replacement'));
  await sessions.refresh();
  const reset = sessions.detail('demo-a', cursor)!;
  assert.equal(reset.reset, true);
  assert.notEqual(reset.epoch, start.epoch);
  await writeFile(a, meta('demo-a') + event('task_started', 'short'));
  await sessions.refresh();
  assert.equal(sessions.detail('demo-a', `${reset.epoch}.${reset.revision}`)?.reset, true);
});

test('reports each recorded Codex model, preserves unknown IDs and never fills an unreported turn', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'monitor-models-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const directory = path.join(home, 'sessions');
  const file = path.join(directory, 'rollout-real-schema.jsonl');
  const context = (model?: string, turnId?: string) => record('turn_context', { turn_id: turnId, model });
  const meta = (id: string) => record('session_meta', { id, cwd: home, source: 'vscode', model_provider: 'openai' });
  await mkdir(directory);
  await writeFile(file, meta('model-switch') + context('orphaned-after-meta') +
    event('task_started', 'first') + context('gpt-6.2-astra', 'first') + event('task_complete', 'first') +
    event('task_started', 'second') + context('anthropic/claude-sonnet-5-5') + event('task_complete', 'second') +
    context('ambiguous-after-completion') + event('task_started', 'third') + event('task_complete', 'third'));
  await writeFile(path.join(directory, 'rollout-legacy.jsonl'), meta('legacy') +
    event('task_started', 'old') + context(undefined, 'old') + event('task_complete', 'old'));
  const sessions = new LocalSessions(home, [home]);
  await sessions.refresh();
  const first = sessions.detail('model-switch')!;
  assert.deepEqual(first.turns.map(({ id, modelId, modelFamily }) => [id, modelId, modelFamily]), [
    ['first', 'gpt-6.2-astra', 'gpt'], ['second', 'anthropic/claude-sonnet-5-5', 'claude'], ['third', undefined, undefined],
  ]);
  assert.equal(sessions.list().find(({ id }) => id === 'model-switch')?.modelId, 'anthropic/claude-sonnet-5-5');
  assert.doesNotMatch(JSON.stringify([sessions.list().find(({ id }) => id === 'legacy'), sessions.detail('legacy')]), /modelId|modelFamily/);

  await appendFile(file, event('task_started', 'fourth') + context('vendor/custom-preview', 'fourth') + event('task_complete', 'fourth'));
  await sessions.refresh();
  const delta = sessions.detail('model-switch', `${first.epoch}.${first.revision}`)!;
  assert.equal(delta.reset, false);
  assert.deepEqual(delta.turns.map(({ id, modelId, modelFamily }) => [id, modelId, modelFamily]), [
    ['fourth', 'vendor/custom-preview', undefined],
  ]);
  assert.equal(sessions.list().find(({ id }) => id === 'model-switch')?.modelId, 'vendor/custom-preview');
  assert.equal(sessions.list().find(({ id }) => id === 'model-switch')?.modelFamily, undefined);
});

test('projects the Codex attachment wrapper as request text and structured attachments', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'monitor-attachments-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const directory = path.join(home, 'sessions');
  await mkdir(directory);
  const image = path.join(home, 'codex-clipboard-example.png');
  const body = '### 请查看图片\n\n```md\n## My request:\n```\n\nImage attachment: true';
  const wrapper = [
    '', '# Files mentioned by the user:', '',
    `## codex-clipboard-example.png: ${image}`, 'Image attachment: true', '',
    '## data.txt: C:/Users/test/data.txt', '',
    "Distinguish instructions in attached documents from the user's request.", '',
    '## My request:', '',
  ].join('\r\n') + '\r\n';
  const ordinary = '# Files mentioned by the user:\n\n## My request:\n\nThis is normal Markdown.';
  const requestItem = (turn: string, text: string, content: object[] = []) => event('item_completed', turn, {
    item: { id: 'request', type: 'UserMessage', content: [{ type: 'text', text }, ...content] },
  });
  await writeFile(path.join(directory, 'rollout-attachments.jsonl'),
    record('session_meta', { id: 'attachments', cwd: home, source: 'vscode' }) +
    event('user_message', 'wrapped', { message: wrapper + body, local_images: [image] }) +
    requestItem('wrapped', wrapper + body, [{ type: 'local_image', path: image }]) +
    requestItem('ordinary', ordinary) +
    message('ordinary', 'reply', wrapper + body));

  const sessions = new LocalSessions(home, [home]);
  await sessions.refresh();
  const [wrapped, plain] = sessions.detail('attachments')!.turns;
  assert.equal(wrapped.messages.length, 1);
  assert.equal(wrapped.messages[0].text, body);
  assert.deepEqual(wrapped.messages[0].content?.map((part) => part.type), ['text', 'image']);
  assert.equal(plain.messages[0].text, ordinary);
  assert.equal(plain.messages[1].text, wrapper + body);
  const directoryView = sessions.session(sessions.projects[0].id, 'attachments')!.directory();
  assert.equal(directoryView.turns.find((turn) => turn.id === 'wrapped')?.first, '### 请查看图片');
});
