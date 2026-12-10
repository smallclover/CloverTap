import assert from 'node:assert/strict';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { configuredModel, toolModel } from '../tool-model.ts';
import { resolvedModel, sessionModel } from '../models.ts';
import { configureSource } from '../tool-sources.ts';
import { project } from '../projects.ts';

test('a positively reported reply keeps its actual model even when it equals the selection', () => {
  assert.deepEqual(sessionModel('gemini-3', 'gemini-3'), { modelId: 'gemini-3', modelFamily: 'gemini',
    modelSource: 'selected', actualModelId: 'gemini-3', actualModelFamily: 'gemini' });
  for (const value of ['auto', 'vendor/Auto', 'unknown', '<synthetic>']) assert.deepEqual(resolvedModel(value), {});
});

test('card model uses live status, preserves Auto and distinguishes unknown sessions from defaults', async t => {
  const active = { id: 'a', status: 'running', updatedAt: '2026-01-01', modelId: 'Auto',
    modelSource: 'selected' as const, actualModelId: 'gemini-3' };
  const recent = { id: 'b', status: 'lastRunning', updatedAt: '2026-01-02', modelId: 'new-model' };
  assert.deepEqual(toolModel([recent, active]), { modelId: 'Auto', modelSource: 'selected', modelFamily: undefined,
    actualModelId: 'gemini-3', actualModelFamily: 'gemini', source: 'active' });
  assert.equal(toolModel([recent])?.source, 'recent');
  const home = await mkdtemp(path.join(tmpdir(), 'clover-model-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  await writeFile(path.join(home, 'config.toml'), 'model="gpt-4"\nprofile="fixture"\n[profiles.fixture]\nmodel="gpt-5"\n');
  const fallback = await configuredModel('codex', home);
  assert.equal(toolModel([], fallback)?.modelId, 'gpt-5');
  assert.equal(toolModel([], fallback)?.source, 'configured');
  assert.equal(toolModel([{ ...active, modelId: undefined }], fallback), undefined);
  assert.equal(toolModel([recent, { ...active, modelId: undefined }], fallback), undefined);
  assert.equal(toolModel([recent])?.modelSource, undefined);
  assert.equal(toolModel([recent], fallback)?.modelId, 'gpt-5');
  assert.equal(toolModel([recent, active], fallback)?.source, 'active');
  assert.equal(toolModel([{ ...recent, updatedAt: '2099-01-01' }], fallback)?.source, 'recent');
});

test('all-project binding discovers future projects without expanding another tool or a selected subset', async t => {
  const home = await mkdtemp(path.join(tmpdir(), 'clover-discovered-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const first = path.join(home, 'first'), second = path.join(home, 'second');
  const bucket = path.join(home, 'projects', 'bucket');
  await Promise.all([mkdir(first), mkdir(second), mkdir(bucket, { recursive: true })]);
  const note = (id: string, cwd: string, model: string, timestamp: string) => writeFile(path.join(bucket, id + '.jsonl'),
    [{ type: 'runtime-config', model }, { type: 'user', uuid: 'question', message: { role: 'user', content: 'Fixture' } }]
      .map(row => JSON.stringify({ ...row, cwd, sessionId: id, timestamp })).join('\n') + '\n');
  const config = { id: 'qoder', enabled: true, home, projectMode: 'discovered' as const };
  const all = await configureSource(config, []);
  const some = await configureSource({ ...config, projectIds: [project(first).id] }, []);
  const legacy = await configureSource({ id: 'codex', enabled: true, home }, []);
  await all.refresh();
  assert.equal(all.list().length, 0);
  await note('one', first, 'gpt-5', '2026-10-01T12:00:00Z');
  await note('two', second, 'private-model', '2026-11-01T12:00:00Z');
  await Promise.all([all.refresh(), some.refresh(), legacy.refresh()]);
  assert.deepEqual(all.list().map(s => s.id).sort(), ['one', 'two']);
  assert.deepEqual(some.list().map(s => s.id), ['one']);
  assert.equal(some.allowed.has(project(second).id), false);
  assert.equal(some.model?.modelId, 'gpt-5');
  assert.equal(all.model?.modelId, 'private-model');
  assert.equal(legacy.allowed.size, 0);
  await mkdir(path.join(home, '.models'));
  await writeFile(path.join(home, '.models', 'default'), JSON.stringify({ key: 'claude-sonnet',
    updatedAt: Date.parse('2026-12-01T12:00:00Z') }));
  await some.refresh();
  assert.equal(some.model?.modelId, 'claude-sonnet');
  assert.equal(some.model?.source, 'configured');
  assert.deepEqual(some.list().map(s => s.id), ['one']);
});
