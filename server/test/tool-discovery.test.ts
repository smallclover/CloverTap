import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { inspectTools, openCodeDefaultLocation } from '../tool-discovery.ts';
import { project } from '../projects.ts';
import { configureSource } from '../tool-sources.ts';
import { HARNESS_UNGROUPED_ID } from '../deepseek-harness.ts';
import { identifyToolDirectory } from '../tool-installation.ts';

test('local discovery previews the selected project without enabling tools or changing global shares', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-catalog-'));
  t.after(() => rm(temp, { recursive: true, force: true }));
  const stateDir = path.join(temp, 'state');
  const home = path.join(temp, 'custom-codex-home');
  const sessions = path.join(home, 'sessions');
  const shared = path.join(temp, 'shared');
  const other = path.join(temp, 'second');
  const absent = path.join(temp, 'uninstalled');
  await Promise.all([stateDir, sessions, shared, other].map((dir) => mkdir(dir, { recursive: true })));
  const unrelated = path.join(temp, 'unrelated-share');
  await mkdir(unrelated);
  const saved = JSON.stringify({ roots: [shared, unrelated] });
  await writeFile(path.join(stateDir, 'projects.json'), saved);
  for (const [id, cwd] of [['one', shared], ['two', other]]) {
    const row = (type: string, payload: object) => JSON.stringify({ type, timestamp: '2026-12-03T10:00:00Z', payload }) + '\n';
    await writeFile(path.join(sessions, 'rollout-' + id + '.jsonl'),
      row('session_meta', { id, cwd, source: 'cli' }) +
      row('event_msg', { type: 'user_message', turn_id: 'first', message: 'fixture ' + id }) +
      row('event_msg', { type: 'task_complete', turn_id: 'first' }));
  }
  const tool = { id: 'codex', home };
  const executable = path.join(temp, 'bin', 'opencode.exe');
  const found = await inspectTools({ op: 'discover', stateDir, tool, tools: [
    { id: 'opencode', url: 'http://127.0.0.1:1' }, { id: 'deepseek-harness', home: absent }] },
    async () => new Map([['opencode', executable]]));
  assert.deepEqual(Object.fromEntries(found.tools!.map(({ id, status }) => [id, status])),
    { opencode: 'found' });
  assert.equal(found.tools![0].executable, executable);
  const manual = await inspectTools({ op: 'identify', stateDir, folder: sessions });
  assert.deepEqual(manual.tools!.map(({ id, status, home }) => [id, status, home]),
    [['codex', 'import', await realpath(home)]]);
  const list = await inspectTools({ op: 'preview', stateDir, tool });
  assert.equal(list.status, 'ready');
  assert.equal(list.sessionCount, 2);
  assert.deepEqual(list.projects!.map((item) => item.sessionCount), [1, 1]);
  assert.doesNotMatch(JSON.stringify(list), /fixture one|fixture two/);
  const key = project(await realpath(other)).id;
  const sample = await inspectTools({ op: 'preview', stateDir, tool, projectId: key });
  assert.equal(sample.sessions!.length, 1);
  assert.equal(sample.sessions![0].titleKind, 'untitled');
  assert.match(sample.sessions![0].preview!, /fixture two/);
  assert.doesNotMatch(JSON.stringify(sample.sessions), /fixture one/);
  assert.equal(sample.sharedProjects!.length, 2);
  const missing = await inspectTools({ op: 'preview', stateDir, tool: { id: 'deepseek-harness', home: absent } });
  assert.equal(missing.status, 'unavailable');
  assert.equal(missing.sharedProjects!.length, 2);
  assert.equal(await readFile(path.join(stateDir, 'projects.json'), 'utf8'), saved);
  await assert.rejects(readFile(path.join(stateDir, 'tools.json')), { code: 'ENOENT' });
});

test('a selected installation stays identifiable without a data directory or sessions', {
  skip: process.platform !== 'win32',
}, async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'clover-installation-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const launcher = path.join(home, 'Qoder Launcher');
  await mkdir(launcher);
  const exe = path.join(launcher, 'Qoder Launcher.exe');
  await writeFile(exe, '');
  assert.deepEqual(await identifyToolDirectory(home), [{ id: 'qoder', executable: await realpath(exe) }]);
  const editor = path.join(home, 'Qoder IDE');
  await mkdir(editor);
  const editorExe = path.join(editor, 'Qoder IDE.exe');
  await writeFile(editorExe, '');
  assert.deepEqual(await identifyToolDirectory(editor), [{ id: 'qoder', executable: await realpath(editorExe) }]);
  const isolated = path.join(home, 'unpopulated-data');
  await mkdir(isolated);
  const empty = await inspectTools({ op: 'preview', stateDir: home, tool: { id: 'qoder', home: isolated }, summaryOnly: true });
  assert.equal(empty.status, 'empty');
  assert.equal(empty.sessionCount, 0);
});

test('Antigravity parent binds both editions and individual edition roots stay separate', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-antigravity-folders-'));
  t.after(() => rm(temp, { recursive: true, force: true }));
  const parent = path.join(temp, '.gemini');
  const app = path.join(parent, 'antigravity');
  const ide = path.join(parent, 'antigravity-ide');
  await mkdir(path.join(app, 'brain'), { recursive: true });
  await mkdir(ide, { recursive: true });
  await writeFile(path.join(ide, 'antigravity_state.pbtxt'), '');
  for (const selected of [parent, app, ide]) {
    assert.deepEqual(await identifyToolDirectory(selected), [{ id: 'antigravity', home: await realpath(selected) }]);
  }
});

test('custom transcript folders use format-specific bounded markers and skip link targets', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-native-folders-'));
  t.after(() => rm(temp, { recursive: true, force: true }));
  const qoder = path.join(temp, 'qoder-copy'), buddy = path.join(temp, 'buddy-copy'), unknown = path.join(temp, 'unknown');
  const qoderRow = { type: 'workspace-directories', directories: [], sessionId: 'one' };
  const buddyRow = { type: 'message', role: 'assistant', id: 'msg', sessionId: 'one', providerData: {}, status: 'completed' };
  for (const [root, row] of [[qoder, qoderRow], [buddy, buddyRow], [unknown, { type: 'fixture', sessionId: 'one' }]] as const) {
    const bucket = path.join(root, 'projects', 'fixture');
    await mkdir(bucket, { recursive: true });
    await writeFile(path.join(bucket, 'one.jsonl'), JSON.stringify(row) + '\n');
  }
  assert.deepEqual(await identifyToolDirectory(qoder), [{ id: 'qoder', home: await realpath(qoder) }]);
  assert.deepEqual(await identifyToolDirectory(buddy), [{ id: 'workbuddy', home: await realpath(buddy) }]);
  assert.deepEqual(await identifyToolDirectory(unknown), []);
  await t.test('directory links cannot import another folder', async (linkTest) => {
    try {
      await symlink(path.join(qoder, 'projects', 'fixture'), path.join(unknown, 'projects', 'linked'),
        process.platform === 'win32' ? 'junction' : 'dir');
    } catch (error) {
      if (!['EPERM', 'EACCES', 'ENOTSUP'].includes((error as NodeJS.ErrnoException).code ?? '')) throw error;
      linkTest.skip('The filesystem does not allow directory links.');
      return;
    }
    assert.deepEqual(await identifyToolDirectory(unknown), []);
  });
  await writeFile(path.join(qoder, 'projects', 'fixture', 'one.jsonl'), [qoderRow, buddyRow].map(row => JSON.stringify(row)).join('\n'));
  assert.deepEqual((await identifyToolDirectory(qoder)).map(option => option.id).sort(), ['qoder', 'workbuddy']);
});

test('a separately registered Codex child keeps an independent share under a global parent', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-codex-registered-child-'));
  t.after(() => rm(temp, { recursive: true, force: true }));
  const parent = path.join(temp, 'parent'), nested = path.join(parent, 'nested'), normal = path.join(parent, 'ordinary');
  const home = path.join(temp, 'codex'), logs = path.join(home, 'sessions');
  await Promise.all([nested, normal, logs].map(folder => mkdir(folder, { recursive: true })));
  const registered = await realpath(nested), shared = project(await realpath(parent));
  await writeFile(path.join(home, '.codex-global-state.json'),
    JSON.stringify({ 'local-projects': { child: { rootPaths: [registered] } } }));
  await writeFile(path.join(temp, 'projects.json'), JSON.stringify({ roots: [parent] }));
  for (const [id, cwd] of [['included', normal], ['excluded', nested]]) {
    const time = '2026-12-03T10:00:00Z';
    const rows = [
      { type: 'session_meta', payload: { id, cwd, source: 'cli' } },
      { type: 'event_msg', payload: { type: 'user_message', turn_id: 'turn', message: 'fixture' } },
    ];
    await writeFile(path.join(logs, 'rollout-' + id + '.jsonl'),
      rows.map(row => JSON.stringify({ ...row, timestamp: time })).join('\n') + '\n');
  }
  const tool = { id: 'codex', enabled: true, home, projectMode: 'discovered' as const, projectIds: [shared.id] };
  const preview = await inspectTools({ op: 'preview', stateDir: temp, tool, summaryOnly: true });
  assert.deepEqual(new Set(preview.projects!.map(item => item.id)), new Set([shared.id, project(registered).id]));
  const source = await configureSource(tool, [shared]);
  await source.refresh();
  assert.deepEqual(source.list().map(row => row.id), ['included']);
  assert.equal(source.allowed.has(project(registered).id), false);
});

test('OpenCode reads local service endpoint settings without returning credentials', async (t) => {
  const home = await mkdtemp(path.join(tmpdir(), 'clover-opencode-location-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const service = path.join(home, 'service.json');
  await writeFile(service, JSON.stringify({ url: 'http://localhost:4407', password: 'fixture' }));
  assert.equal(await openCodeDefaultLocation(home), 'http://127.0.0.1:4407');
  await writeFile(service, JSON.stringify({ url: 'http://user:fixture@127.0.0.1:4407', password: 'fixture' }));
  await writeFile(path.join(home, 'opencode.jsonc'), '{ /* local */ "server": {"port": 4408, "hostname": "::1"} }');
  assert.equal(await openCodeDefaultLocation(home), 'http://[::1]:4408');
});

test('Harness previews desktop group order, multiple titles and all pages, independently of physical root grants', async (t) => {
  const temp = await mkdtemp(path.join(tmpdir(), 'clover-harness-groups-'));
  t.after(() => rm(temp, { recursive: true, force: true }));
  const home = path.join(temp, 'harness'), registry = path.join(home, 'storages');
  const physical = path.join(temp, 'global'), historic = path.join(temp, 'removed-workspace');
  await Promise.all([registry, physical].map(p => mkdir(p, {recursive: true})));
  const workspace = { id: 'folder', title: 'Notebook', path: historic, sessionIds: ['note-a', 'note-b'] };
  await writeFile(path.join(registry, 'workspace.json'), JSON.stringify({
    global: {workspaceIds: ['folder'], archivedSessionIds: []}, tables: {workspaces: {folder: workspace}},
  }));
  await writeFile(path.join(temp, 'projects.json'), JSON.stringify({roots:[physical]}));
  async function note(id: string, cwd: string) {
    const dir = path.join(home,'sessions','bucket',id);
    await mkdir(dir, { recursive: true });
    const lines = [
      {type:'session', version:4, id, cwd, createdAt:10000, delegationDepth:0},
      {type:'turn/start', seq:1, time:10001, data:{turn:1}},
      {type:'user/message', seq:2, time:10002, data:{role:'user', id:'q', source:{kind:'user'},
        content:[{type:'text',text:'Fixture '+id}] }},
    ];
    await writeFile(path.join(dir,'session.v4.jsonl'),lines.map(row=>JSON.stringify(row)).join('\n')+'\n');
  }
  await Promise.all([...workspace.sessionIds.map(id=>note(id,historic)),
    ...Array.from({length:22}, (_,i)=>note('loose-'+i, physical))]);
  const tool = {id:'deepseek-harness', enabled:true, home};
  const req = {op:'preview' as const, stateDir:temp, tool};
  const result = await inspectTools(req);
  assert.equal(result.projectMode, 'workspaces');
  assert.deepEqual(result.projects!.map(p=>[p.name,p.sessionCount]), [['Notebook',2],['未分组',22]]);
  assert.equal(result.sampleProjectId, project(historic).id);
  assert.deepEqual(result.sessions!.map(s=>s.id), ['note-a','note-b']);
  assert.equal(result.sessionCount, 24);
  const first = await inspectTools({...req,projectId:HARNESS_UNGROUPED_ID});
  const more = await inspectTools({...req,projectId:HARNESS_UNGROUPED_ID,offset:first.nextOffset!});
  assert.equal(first.sessions!.length,20);
  assert.equal(more.sessions!.length,2);
  assert.equal(new Set([...first.sessions!,...more.sessions!].map(s=>s.id)).size,22);
  const old = await configureSource(tool,[project(physical)]);
  await old.refresh();
  assert.equal(old.allowed.has(HARNESS_UNGROUPED_ID),false);
  assert.equal(old.list().every(s=>s.projectId===project(physical).id),true);
  const scoped = await configureSource({...tool,projectMode:'workspaces',projectIds:[project(historic).id]},[project(physical)]);
  await scoped.refresh();
  assert.deepEqual(scoped.list().map(s=>s.id).sort(),workspace.sessionIds);
  assert.equal(scoped.allowed.has(HARNESS_UNGROUPED_ID),false);
});
