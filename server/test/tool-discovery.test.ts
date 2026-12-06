import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { inspectTools } from '../tool-discovery.ts';
import { project } from '../projects.ts';
import { configureSource } from '../tool-sources.ts';
import { HARNESS_UNGROUPED_ID } from '../deepseek-harness.ts';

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
  const found = await inspectTools({ op: 'discover', stateDir, tool, tools: [
    { id: 'opencode', url: 'http://127.0.0.1:1' }, { id: 'deepseek-harness', home: absent }] });
  assert.deepEqual(Object.fromEntries(found.tools!.map(({ id, status }) => [id, status])),
    { codex: 'found', opencode: 'manual', 'deepseek-harness': 'missing' });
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
