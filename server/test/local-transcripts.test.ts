import assert from 'node:assert/strict';
import fs, { mkdir, mkdtemp, realpath, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import type { TestContext } from 'node:test';
import { pathToFileURL } from 'node:url';
import { LocalTranscriptSessions, TranscriptIndex, discoverTranscriptProjects } from '../local-transcripts.ts';
import { project } from '../projects.ts';

const timestamp = '2026-11-20T12:00:00.000Z';
async function fixture(t: TestContext) {
  const root = await realpath(await mkdtemp(path.join(tmpdir(), 'clover-transcripts-')));
  t.after(() => rm(root, { recursive: true, force: true }));
  const shared = path.join(root, 'shared');
  const hidden = path.join(shared, 'hidden');
  await mkdir(hidden, { recursive: true });
  async function journal(file: string, rows: object[]) {
    await mkdir(path.dirname(file), { recursive: true });
    await writeFile(file, rows.map(row => JSON.stringify(row)).join('\n') + '\n{"partial":');
  }
  return { root, shared, hidden, journal };
}

test('Qoder direct and official transcript paths deduplicate and keep tool events out of conversation', async t => {
  const f = await fixture(t), home = path.join(f.root, '.qoder');
  const bucket = path.join(home, 'projects', 'encoded-directory');
  const sessionId = 'qoder-demo';
  const auth = { cwd: f.shared, sessionId, timestamp };
  const rows = [
    { ...auth, type: 'workspace-directories', directories: [f.shared] },
    { ...auth, type: 'runtime-config', model: 'auto' },
    { ...auth, type: 'user', uuid: 'question', message: { role: 'user', content: 'Synthetic question' } },
    { ...auth, type: 'user', uuid: 'tool-result', message: { role: 'user', content: [{ type: 'tool_result', content: 'internal' }] } },
    { ...auth, type: 'assistant', uuid: 'answer', message: { role: 'assistant', model: 'qwen3', stop_reason: 'end_turn', content: [
      { type: 'thinking', thinking: 'internal' }, { type: 'text', text: 'Synthetic reply' },
    ] } },
    { ...auth, isSidechain: true, type: 'user', uuid: 'subagent', message: { role: 'user', content: 'internal' } },
  ];
  await f.journal(path.join(bucket, sessionId + '.jsonl'), rows);
  await f.journal(path.join(bucket, 'transcript', sessionId + '.jsonl'), rows);
  const projects = await discoverTranscriptProjects('qoder', home);
  assert.deepEqual(projects.map(p => p.id), [project(f.shared).id]);
  const source = new LocalTranscriptSessions('qoder', home, projects);
  await source.refresh();
  assert.deepEqual(source.list().map(s => [s.id, s.modelId, s.actualModelId, s.modelSource]),
    [[sessionId, 'auto', 'qwen3', 'selected']]);
  const detail = await source.detail(projects[0].id, sessionId);
  assert.deepEqual(detail?.turns[0]?.messages.map(m => m.text), ['Synthetic question', 'Synthetic reply']);
  assert.equal(detail?.turns[0]?.status, 'completed');
  assert.equal((await source.detail(projects[0].id, sessionId, { after: detail?.epoch + '.' + detail?.revision }))?.reset, false);
});

test('WorkBuddy keeps selected and actual models and rechecks workspace ownership on history reads', async t => {
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const bucket = path.join(home, 'projects', 'encoded-directory');
  const sessionId = 'workbuddy-demo', file = path.join(bucket, sessionId + '.jsonl');
  const rows = (cwd: string) => {
    const auth = { cwd, sessionId, timestamp: Date.parse(timestamp) };
    return [
      { ...auth, type: 'ai-title', aiTitle: 'Synthetic title' },
      { ...auth, type: 'message', role: 'user', id: 'q', content: [{ type: 'input_text', text: 'Synthetic question' }] },
      { ...auth, type: 'reasoning', role: 'assistant', content: [{ type: 'output_text', text: 'internal' }] },
      { ...auth, type: 'message', role: 'assistant', id: 'a', status: 'completed',
        content: [{ type: 'output_text', text: 'Synthetic reply' }],
        providerData: { requestModelId: 'auto', model: 'glm-5.3' } },
    ];
  };
  await f.journal(file, rows(f.shared));
  const visible = project(f.shared), hidden = project(f.hidden);
  const source = new LocalTranscriptSessions('workbuddy', home, [visible, hidden]);
  await source.refresh();
  assert.deepEqual(source.list().map(s => [s.projectId, s.title, s.modelId, s.actualModelId, s.modelSource]),
    [[visible.id, 'Synthetic title', 'auto', 'glm-5.3', 'selected']]);
  const detail = await source.detail(visible.id, sessionId);
  assert.deepEqual(detail?.turns[0]?.messages.map(m => m.text), ['Synthetic question', 'Synthetic reply']);
  await f.journal(file, rows(f.hidden));
  assert.equal(await source.detail(visible.id, sessionId), undefined);
  await source.refresh();
  assert.equal(source.list()[0]?.projectId, hidden.id);
  assert.equal(await source.directory(visible.id, sessionId), undefined);
  assert.equal(await source.attachment(hidden.id, sessionId, 'arbitrary', true), undefined);
});

test('WorkBuddy applies a fresh session database choice only to the matching shared transcript', async t => {
  let database: DatabaseSync | undefined;
  t.after(() => database?.close());
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const shared = project(f.shared), hidden = project(f.hidden), at = Date.parse(timestamp);
  const record = (bucket: string, sessionId: string, cwd: string, time: number, model: string) => f.journal(
    path.join(home, 'projects', bucket, sessionId + '.jsonl'),
    [{ cwd, sessionId, type: 'message', role: 'assistant', id: 'a', timestamp: time, status: 'completed',
      content: [{ type: 'output_text', text: 'Synthetic archived response' }],
      providerData: { requestModelId: model, model: 'glm-5.3' } }],
  );
  await record('public', 'same-id', f.shared, at, 'auto');
  await record('public', 'newer-log', f.shared, at + 3000, 'auto');
  await record('private', 'same-id', f.hidden, at + 9000, 'claude-sonnet');
  database = new DatabaseSync(path.join(home, 'workbuddy.db'));
  database.exec(`PRAGMA journal_mode = WAL; PRAGMA wal_autocheckpoint = 0;
    CREATE TABLE sessions (id TEXT, cwd TEXT, updated_at INTEGER, model TEXT)`);
  const add = database.prepare('INSERT INTO sessions VALUES (?, ?, ?, ?)');
  add.run('same-id', f.hidden, at + 9000, 'claude-sonnet');
  add.run('newer-log', f.shared, at + 2000, 'gpt-6.2');
  add.run('metadata-only', f.shared, at + 9500, 'gpt-6.2');
  const index = new TranscriptIndex('workbuddy', home);
  const source = new LocalTranscriptSessions('workbuddy', home, [shared, hidden], index, [shared.id]);
  await source.refresh();
  const state = () => source.list().map(s => [s.id, s.modelId, s.actualModelId, s.updatedAt]);
  assert.deepEqual(state(), [
    ['newer-log', 'auto', 'glm-5.3', new Date(at + 3000).toISOString()],
    ['same-id', 'auto', 'glm-5.3', timestamp],
  ]);
  assert.equal(await source.detail(hidden.id, 'same-id'), undefined);
  const bodyOpens = t.mock.method(fs, 'open');
  const choose = database.prepare("UPDATE sessions SET cwd = ?, updated_at = ?, model = ? WHERE id = 'same-id'");
  choose.run(f.shared, at + 4000, 'auto');
  await source.refresh();
  assert.deepEqual(state()[0], ['same-id', 'auto', 'glm-5.3', new Date(at + 4000).toISOString()]);
  choose.run(f.shared, at + 5000, 'gpt-6.2');
  await source.refresh();
  assert.deepEqual(state()[0], ['same-id', 'gpt-6.2', undefined, new Date(at + 5000).toISOString()]);
  assert.equal(bodyOpens.mock.callCount(), 0);
  assert.equal((await source.detail(shared.id, 'same-id'))?.turns[0]?.actualModelId, 'glm-5.3');

  add.run('same-id', f.shared, at + 6000, 'ambiguous');
  await source.refresh();
  assert.deepEqual(state()[1], ['same-id', 'auto', 'glm-5.3', timestamp]);
});

test('WorkBuddy projects visible questions without injected context or attachment path text', async t => {
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const sessionId = 'wrapped', cwd = f.shared;
  const ask = (id: string, ...texts: string[]) => ({
    cwd, sessionId, id, timestamp, type: 'message', role: 'user', providerData: { agent: 'fixture' },
    content: texts.map(text => ({ type: 'input_text', text })),
  });
  const ordinary = '<user_query>Literal XML</user_query> and <system-reminder>inline example</system-reminder>';
  const embedded = 'Which <user_query>form</user_query> should I use?';
  await f.journal(path.join(home, 'projects', 'encoded', sessionId + '.jsonl'), [
    ask('first', '<system-reminder data-role="user-context">runtime-internal\n</system-reminder>\n' +
      `<user_query>\n${embedded}\n</user_query>`, '<image_local_path>local-only.png</image_local_path>'),
    ask('literal', ordinary),
    ask('broken', '<system-reminder data-role="user-context">truncated-internal'),
  ]);
  const p = project(cwd), source = new LocalTranscriptSessions('workbuddy', home, [p]);
  await source.refresh();
  assert.equal(source.list()[0]?.title, embedded);
  const detail = await source.detail(p.id, sessionId);
  assert.deepEqual(detail?.turns.flatMap(turn => turn.messages.map(message => message.text)), [embedded, ordinary]);
  assert.doesNotMatch(JSON.stringify(detail), /runtime-internal|local-only\.png|truncated-internal/);
  assert.deepEqual((await source.directory(p.id, sessionId))?.turns.map(turn => turn.first), [ordinary, embedded]);
});

test('a deleted WorkBuddy workspace keeps its own history scope beneath an existing project', async t => {
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const bucket = path.join(home, 'projects', 'encoded-directory');
  const cwd = path.join(f.shared, 'deleted-project'), sessionId = 'moved';
  await mkdir(cwd);
  await f.journal(path.join(bucket, sessionId + '.jsonl'), [
    { cwd, sessionId, timestamp, type: 'message', role: 'user', id: 'q',
      content: [{ type: 'input_text', text: 'Synthetic archived request' }] },
  ]);
  await rm(cwd, { recursive: true });
  const projects = await discoverTranscriptProjects('workbuddy', home);
  const historic = project(cwd), parent = project(f.shared);
  assert.deepEqual(projects, [historic]);
  const source = new LocalTranscriptSessions('workbuddy', home, [parent, historic]);
  await source.refresh();
  assert.equal(source.list()[0]?.projectId, historic.id);
  assert.equal(await source.detail(parent.id, sessionId), undefined);
  assert.equal((await source.detail(historic.id, sessionId))?.turns[0]?.messages[0]?.text,
    'Synthetic archived request');
});

test('shared discovery and refresh read only new or changed transcripts as project scope expands', async t => {
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const index = new TranscriptIndex('workbuddy', home);
  const src = (projects = []) => new LocalTranscriptSessions('workbuddy', home, projects, index);
  const discover = () => discoverTranscriptProjects('workbuddy', home, index);
  const diary = (sessionId: string, cwd: string, text: string, model: string) => f.journal(
    path.join(home, 'projects', 'encoded-directory', sessionId + '.jsonl'),
    [{ cwd, sessionId, timestamp, type: 'message', role: 'assistant', id: 'a', status: 'completed',
      content: [{ type: 'output_text', text }], providerData: { requestModelId: model } }],
  );
  const bodyOpens = t.mock.method(fs, 'open');
  const empty = src();
  await empty.refresh();
  assert.deepEqual(await discover(), []);
  assert.equal(bodyOpens.mock.callCount(), 0);

  await diary('first', f.shared, 'Synthetic first reply', 'gpt-6.2');
  const granted = await discover();
  const first = new LocalTranscriptSessions('workbuddy', home, granted, index);
  await first.refresh();
  assert.equal(first.list()[0]?.modelId, 'gpt-6.2');
  const detail = await first.detail(granted[0].id, 'first');
  assert.equal(detail?.turns[0]?.messages[0]?.text, 'Synthetic first reply');
  assert.equal(bodyOpens.mock.callCount(), 1);

  await diary('hidden', f.hidden, 'Synthetic hidden reply', 'claude-sonnet');
  const expanded = await discover();
  assert.deepEqual(new Set(expanded.map(p => p.id)), new Set([project(f.shared).id, project(f.hidden).id]));
  const replaced = new LocalTranscriptSessions('workbuddy', home, expanded, index);
  await replaced.refresh();
  // Source membership describes all owners. A caller's project grant is applied
  // outside the index, so rebuilding against the same cache does not reassign.
  assert.equal(await replaced.detail(project(f.shared).id, 'hidden'), undefined);
  assert.equal(replaced.list().find(s => s.id === 'hidden')?.projectId, project(f.hidden).id);
  assert.equal((await replaced.detail(granted[0].id, 'first'))?.epoch, detail?.epoch);
  await discover();
  await replaced.refresh();
  assert.equal(bodyOpens.mock.callCount(), 2);

  await diary('first', f.shared, 'Synthetic updated longer reply', 'gemini-4-neon');
  await discover();
  await replaced.refresh();
  assert.equal(replaced.list().find(s => s.id === 'first')?.modelId, 'gemini-4-neon');
  assert.equal(bodyOpens.mock.callCount(), 3);
});

test('project discovery and session listing reuse summaries after transcript bodies are evicted', async t => {
  const f = await fixture(t), home = path.join(f.root, '.workbuddy');
  const index = new TranscriptIndex('workbuddy', home);
  const directory = path.join(home, 'projects', 'encoded-directory');
  const count = 67;
  for (let i = 0; i < count; i++) {
    const sessionId = 'session-' + i;
    await f.journal(path.join(directory, sessionId + '.jsonl'), [
      { cwd: f.shared, sessionId, timestamp, type: 'message', role: 'user', id: 'q',
        content: [{ type: 'input_text', text: 'Synthetic request' }] },
    ]);
  }
  const bodyOpens = t.mock.method(fs, 'open');
  const projects = await discoverTranscriptProjects('workbuddy', home, index);
  const source = new LocalTranscriptSessions('workbuddy', home, projects, index);
  await source.refresh();
  await discoverTranscriptProjects('workbuddy', home, index);
  await source.refresh();
  assert.equal(source.list().length, count);
  assert.equal(bodyOpens.mock.callCount(), count);
});

test('Antigravity App and IDE accept structured transcripts and keep IDs distinct and scope intact', async t => {
  const f = await fixture(t), home = path.join(f.root, '.gemini'), nativeId = 'same-id';
  const file = (variant: string, id: string, name = 'transcript.jsonl') =>
    path.join(home, variant, 'brain', id, '.system_generated', 'logs', name);
  const rows = (workspacePaths: string[], reply: string) => [
    { type: 'SESSION_METADATA', workspacePaths },
    { source: 'USER_EXPLICIT', type: 'USER_INPUT', step_index: 0, created_at: timestamp,
      content: '<USER_REQUEST>Synthetic prompt</USER_REQUEST><ADDITIONAL_METADATA>internal</ADDITIONAL_METADATA>' },
    { source: 'MODEL', type: 'PLANNER_RESPONSE', step_index: 1, created_at: timestamp, status: 'DONE',
      content: reply, thinking: 'internal', model: 'gemini-4-neon-high' },
  ];
  await f.journal(file('antigravity', nativeId), rows([f.shared], 'Synthetic app reply'));
  await f.journal(file('antigravity-ide', nativeId, 'transcript_full.jsonl'), rows([f.shared], 'Synthetic IDE reply'));
  await f.journal(file('antigravity', 'unscoped'), rows([], 'Unscoped'));
  await f.journal(file('antigravity', 'cross-scope'), rows([f.shared, f.hidden], 'Cross scope'));
  const projects = await discoverTranscriptProjects('antigravity', home);
  assert.deepEqual(projects.map(p => p.id), [project(f.shared).id]);
  const source = new LocalTranscriptSessions('antigravity', home, [...projects, project(f.hidden)]);
  await source.refresh();
  const sessions = source.list();
  assert.equal(sessions.length, 2);
  assert.notEqual(sessions[0].id, sessions[1].id);
  for (const s of sessions) {
    assert.equal(s.modelFamily, 'gemini');
    assert.equal(s.modelSource, 'reported');
    const detail = await source.detail(s.projectId, s.id);
    assert.equal(detail?.turns[0]?.messages[0]?.text, 'Synthetic prompt');
    assert.doesNotMatch(JSON.stringify(detail), /internal|Unscoped|Cross scope/);
  }
});

test('Antigravity joins native transcript IDs to their own App or IDE SQLite workspace, including WAL updates', async t => {
  const databases: DatabaseSync[] = [];
  t.after(() => { for (const database of databases) database.close(); });
  const f = await fixture(t), home = path.join(f.root, '.gemini');
  const app = path.join(home, 'antigravity'), ide = path.join(home, 'antigravity-ide');
  const shared = project(f.shared), hidden = project(f.hidden);
  const uri = (dir: string) => pathToFileURL(dir).href.replace(/^file:\/\/\/([a-z]):\//i, 'file:///$1%3A/');
  const db = async (dir: string) => {
    await mkdir(dir, { recursive: true });
    const database = new DatabaseSync(path.join(dir, 'conversation_summaries.db'));
    databases.push(database);
    database.exec(`PRAGMA journal_mode = WAL; PRAGMA wal_autocheckpoint = 0;
      CREATE TABLE conversation_summaries (
        conversation_id TEXT, title TEXT, workspace_uris TEXT, parent_conversation_id TEXT, app_data_dir TEXT
      )`);
    return database;
  };
  const appDb = await db(app), ideDb = await db(ide);
  const add = (database: DatabaseSync, id: string, workspaceUris: string[], origin: string, parent = '') => database
    .prepare('INSERT INTO conversation_summaries VALUES (?, ?, ?, ?, ?)')
    .run(id, 'Synthetic SQLite title', JSON.stringify(workspaceUris), parent, origin);
  const record = (dir: string, id: string, cwd?: string) => f.journal(
    path.join(dir, 'brain', id, '.system_generated', 'logs', 'transcript.jsonl'),
    [{ source: 'USER_EXPLICIT', type: 'USER_INPUT', step_index: 0, created_at: timestamp,
      content: 'Synthetic question', ...(cwd && { cwd }) }],
  );
  add(appDb, 'same', [uri(f.shared)], 'antigravity');
  add(ideDb, 'same', [uri(f.hidden)], ide);
  add(appDb, 'conflict', [uri(f.hidden)], 'antigravity');
  add(appDb, 'invalid-uri', ['file://remote.example/path'], 'antigravity');
  add(appDb, 'invalid-peer', [uri(f.shared), 'https://example.com/'], 'antigravity');
  add(appDb, 'wrong-root', [uri(f.shared)], 'antigravity-ide');
  add(appDb, 'subagent', [uri(f.shared)], 'antigravity', 'some-parent');
  add(appDb, 'duplicate', [uri(f.shared)], 'antigravity');
  add(appDb, 'duplicate', [uri(f.hidden)], 'antigravity');
  await record(app, 'same');
  await record(ide, 'same');
  await record(app, 'unassigned');
  await record(app, 'conflict', f.shared);
  await record(app, 'invalid-uri', f.shared);
  await record(app, 'invalid-peer', f.shared);
  await record(app, 'wrong-root', f.shared);
  await record(app, 'subagent', f.shared);
  await record(app, 'duplicate', f.shared);
  // A matching ID in another product root cannot give this copied log a grant.
  add(ideDb, 'only-ide', [uri(f.shared)], 'antigravity-ide');
  await record(app, 'only-ide');

  const index = new TranscriptIndex('antigravity', home);
  const source = new LocalTranscriptSessions('antigravity', home, [shared, hidden], index);
  const projects = await discoverTranscriptProjects('antigravity', home, index);
  assert.deepEqual(new Set(projects.map(p => p.id)), new Set([shared.id, hidden.id]));
  await source.refresh();
  const entries = source.list();
  assert.equal(entries.length, 2);
  const appSession = entries.find(r => r.projectId === shared.id)!;
  const ideSession = entries.find(r => r.projectId === hidden.id)!;
  assert.notEqual(appSession.id, ideSession.id);
  assert.equal(appSession.title, 'Synthetic SQLite title');
  assert.equal((await source.detail(shared.id, appSession.id))?.turns[0]?.messages[0]?.text, 'Synthetic question');
  assert.equal(await source.detail(shared.id, ideSession.id), undefined);

  appDb.prepare("UPDATE conversation_summaries SET workspace_uris = ? WHERE conversation_id = 'same'")
    .run(JSON.stringify([uri(f.hidden)]));
  assert.equal(await source.detail(shared.id, appSession.id), undefined);
  await source.refresh();
  assert.deepEqual(source.list().map(s => s.projectId), [hidden.id, hidden.id]);
  assert.equal((await source.detail(hidden.id, appSession.id))?.turns[0]?.messages[0]?.text, 'Synthetic question');
});
