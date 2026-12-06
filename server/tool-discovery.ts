// Local desktop helper. Previewing a source never persists settings or exposes a phone route.
import { readFile, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { LocalSessions } from './codex-log.ts';
import { DeepSeekHarnessSessions, discoverDeepSeekGroups } from './deepseek-harness.ts';
import { openCodeOrigin, OpenCodeSessions, openCodePreviewRows } from './opencode.ts';
import { canonical, journalFiles, journalHeader, project, within } from './projects.ts';
import type { Project } from './projects.ts';
import { configuredTools, codexHome, harnessHome, toolCatalog } from './tool-sources.ts';
import type { ToolConfig } from './tool-sources.ts';
import { sessionTitle } from './turns.ts';
import type { SessionTitle, Turn } from './turns.ts';

type Input = { op: 'discover' | 'preview'; stateDir: string; codexHome?: string; tool?: Partial<ToolConfig>;
  tools?: Partial<ToolConfig>[]; projectId?: string; offset?: number; summaryOnly?: boolean };
type Row = { id: string; root: string; title?: string; updatedAt: string; file?: string };
type PreviewSession = SessionTitle & { id: string; updatedAt: string; projectId: string; preview?: string };

function sortedProjects(roots: string[]) {
  return roots.map(project).sort((a, b) => b.root.length - a.root.length);
}

function location(id: string, input: Input, stored: ToolConfig[]) {
  const config = { ...stored.find((item) => item.id === id), ...(input.tools ?? []).find((item) => item.id === id),
    ...(input.tool?.id === id ? input.tool : {}) };
  if (id === 'opencode') return { url: openCodeOrigin(config.url || 'http://127.0.0.1:4096') };
  const home = config.home || (id === 'codex' ? input.codexHome || codexHome() : harnessHome());
  if (!path.isAbsolute(home)) throw new Error('请选择绝对路径。');
  return { home };
}

async function rememberedRoots(state: string) {
  try {
    const saved = JSON.parse((await readFile(path.join(state, 'projects.json'), 'utf8')).replace(/^\uFEFF/, ''));
    if (!Array.isArray(saved?.roots)) throw new Error('无法读取已共享的项目。');
    return canonical(saved.roots);
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code === 'ENOENT') return [];
    throw err;
  }
}

async function codexRows(home: string): Promise<Row[]> {
  const files = await journalFiles(home);
  const titles = new Map<string, string>();
  const index = await readFile(path.join(home, 'session_index.jsonl'), 'utf8').catch(() => '');
  for (const line of index.split('\n')) {
    try {
      const row = JSON.parse(line);
      if (typeof row?.thread_name === 'string' && row.thread_name.trim()) titles.set(row.id, row.thread_name);
    } catch { /* writers may leave a partial line */ }
  }
  const rows: Row[] = [];
  for (let i = 0; i < files.length; i += 12) {
    await Promise.all(files.slice(i, i + 12).map(async (file) => {
      const meta = await journalHeader(file);
      const modified = meta && await stat(file).catch(() => undefined);
      if (meta && modified) rows.push({ ...meta, title: titles.get(meta.id), updatedAt: modified.mtime.toISOString(), file });
    }));
  }
  return rows;
}

function excerpt(turns: Turn[] | undefined) {
  const turn = turns?.findLast((entry) => entry.messages.some((message) => message.text.trim()));
  if (!turn) return;
  const request = turn.messages.find((message) => message.role === 'user' && message.text.trim());
  const reply = turn.messages.findLast((message) => message.role === 'assistant' && message.text.trim());
  return [request && '问 · ' + request.text.trim().slice(0, 144), reply && '答 · ' + reply.text.trim().slice(0, 144)]
    .filter(Boolean).join('\n');
}

function knownProjects(remembered: string[], discovered: string[]) {
  // Preserve already shared ancestors as the owner of historic subdirectories.
  return sortedProjects([...new Set([...remembered, ...discovered.filter((root) => !remembered.some((base) => within(base, root)))])]);
}

async function fileOrApiPreview(id: string, local: { url?: string; home?: string }, remembered: string[], selected?: string) {
  const rows = id === 'codex' ? await codexRows(local.home!) : await openCodePreviewRows(local.url!);
  const roots = await canonical([...new Set(rows.map((item) => item.root))]);
  const projects = knownProjects(remembered, roots);
  const owned = new Map<string, { row: Row; owner: Project }>();
  const candidates = new Map<string, Promise<string | undefined>>();
  for (const row of rows) {
    if (!path.isAbsolute(row.root)) continue;
    const owner = projects.find((item) => within(item.root, row.root));
    if (!owner) continue;
    if (!candidates.has(row.root)) candidates.set(row.root, realpath(row.root).catch(() => undefined));
    const full = await candidates.get(row.root);
    if (!full || owner.id !== projects.find((item) => within(item.root, full))?.id) continue;
    const key = owner.id + '/' + row.id;
    if (!owned.has(key) || owned.get(key)!.row.updatedAt < row.updatedAt) owned.set(key, { row, owner });
  }
  const ordered = [...owned.values()].sort((a, b) => b.row.updatedAt.localeCompare(a.row.updatedAt));
  const sessions = ordered.map(({ row, owner }) => ({ id: row.id, ...sessionTitle(row.title?.trim() || undefined),
    updatedAt: row.updatedAt, projectId: owner.id }));
  const sample = ordered.find(({ owner }) => owner.id === selected);
  let preview: string | undefined;
  if (sample) {
    const { row, owner } = sample;
    if (id === 'codex') {
      const logs = new LocalSessions(local.home!, projects.map((item) => item.root));
      await logs.refresh([row.file!]);
      preview = excerpt(logs.session(owner.id, row.id)?.detail()?.turns);
    } else {
      const source = new OpenCodeSessions(local.url!, projects, process.env.CLOVERTAP_OPENCODE_USERNAME || 'opencode',
        process.env.CLOVERTAP_OPENCODE_PASSWORD);
      preview = excerpt(await source.previewTurns(owner.id, row.id));
    }
  }
  const used = new Set(sessions.map((session) => session.projectId));
  return { projects: projects.filter((p) => used.has(p.id)), sessions, preview };
}

async function harnessPreview(home: string, remembered: string[], selected?: string) {
  const groups = await discoverDeepSeekGroups(home);
  const registered = groups.some((group) => group.kind !== 'directory') ||
    await stat(path.join(home, 'storages', 'workspace.json')).then(() => true, () => false);
  const projects = registered ? groups : knownProjects(remembered, groups.map((group) => group.root));
  const source = new DeepSeekHarnessSessions(home, projects, { registryGroups: registered });
  await source.refresh();
  if (source.status !== 'ready') throw new Error('无法打开会话目录。');
  const sessions = source.list().sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
  const sample = sessions.find((row) => row.projectId === selected);
  const preview = sample && excerpt((await source.detail(sample.projectId, sample.id, {}))?.turns);
  const used = new Set(sessions.map((session) => session.projectId));
  return { projects: registered ? projects : projects.filter((p) => used.has(p.id)),
    registered, sessions, preview };
}

export async function inspectTools(input: Input) {
  if (!input?.stateDir || !path.isAbsolute(input.stateDir)) throw new Error('缺少本机设置目录。');
  const stored = await configuredTools(input.stateDir);
  if (input.op === 'discover') {
    const tools = await Promise.all(Array.from(toolCatalog.values(), async ({ id, name, kind, capabilities }) => {
      const local = location(id, input, stored);
      let status = 'found';
      try {
        if (local.url) await openCodePreviewRows(local.url, true);
        else if (!(await stat(path.join(local.home!, 'sessions'))).isDirectory()) status = 'missing';
      } catch { status = local.url ? 'manual' : 'missing'; }
      return { id, name, kind, capabilities, status, ...local };
    }));
    return { tools };
  }
  const id = input.tool?.id;
  if (input.op !== 'preview' || !id || !toolCatalog.has(id)) throw new Error('请选择已支持的工具。');
  const remembered = await rememberedRoots(input.stateDir);
  const sharedProjects = sortedProjects(remembered);
  try {
    const local = location(id, input, stored);
    if (local.home && !(await stat(path.join(local.home, 'sessions'))).isDirectory()) throw new Error();
    const selected = input.summaryOnly === true ? undefined : input.projectId;
    const data = id === 'deepseek-harness' ? await harnessPreview(local.home!, remembered, selected)
      : await fileOrApiPreview(id, local, remembered, selected);
    const counts = new Map<string, number>();
    for (const row of data.sessions) {
      counts.set(row.projectId, (counts.get(row.projectId) ?? 0) + 1);
    }
    const registered = 'registered' in data && data.registered;
    const sampleProjectId = input.projectId && data.projects.some(p => p.id === input.projectId)
      ? input.projectId : registered ? data.projects[0]?.id : data.sessions[0]?.projectId ?? data.projects[0]?.id;
    const info = { id, status: counts.size ? 'ready' : 'empty', sharedProjects, sampleProjectId,
      projects: data.projects.map((item) => ({ ...item, sessionCount: counts.get(item.id) ?? 0 })),
      sessionCount: data.sessions.length };
    if (input.summaryOnly === true) {
      return { id, status: info.status, sharedProjects, projects: info.projects, sessionCount: info.sessionCount,
        ...(registered ? { projectMode: 'workspaces' } : {}) };
    }
    const sample = (row: typeof data.sessions[number], withExcerpt: boolean): PreviewSession => ({
      id: row.id, title: row.title, ...(row.titleKind ? { titleKind: row.titleKind } : {}),
      projectId: row.projectId, updatedAt: row.updatedAt,
      ...(withExcerpt && data.preview ? { preview: data.preview } : {}),
    });
    if (registered) {
      const group = data.sessions.filter(row => row.projectId === sampleProjectId);
      const offset = Number.isSafeInteger(input.offset) && input.offset! >= 0 ? input.offset! : 0;
      const end = offset + 20;
      return { ...info, projectMode: 'workspaces', sessions: group.slice(offset, end)
        .map((row, i) => sample(row, i === 0 && offset === 0)), nextOffset: end < group.length ? end : null };
    }
    const latest = new Map<string, PreviewSession>();
    for (const row of data.sessions) {
      if (!latest.has(row.projectId) && (!input.projectId || row.projectId === input.projectId)) {
        latest.set(row.projectId, sample(row, row.projectId === input.projectId));
      }
    }
    return { ...info, sessions: [...latest.values()] };
  } catch {
    return { id, status: 'unavailable', sharedProjects, projects: [], sessionCount: 0, sessions: [] };
  }
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  try {
    let input = '';
    for await (const chunk of process.stdin.setEncoding('utf8')) {
      input += chunk;
      if (input.length > 256 * 1024) throw new Error('请求过长。');
    }
    console.log(JSON.stringify(await inspectTools(JSON.parse(input.replace(/^\uFEFF/, '')))));
  } catch { console.error('无法读取工具配置或请求。'); process.exitCode = 1; }
}
