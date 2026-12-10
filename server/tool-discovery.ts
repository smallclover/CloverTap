// Local desktop helper. Previewing a source never persists settings or exposes a phone route.
import { readFile, realpath, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { parse as parseJsonc } from 'jsonc-parser';
import { LocalSessions } from './codex-log.ts';
import { DeepSeekHarnessSessions, discoverDeepSeekGroups } from './deepseek-harness.ts';
import { openCodeOrigin, OpenCodeSessions, openCodePreviewRows } from './opencode.ts';
import { canonical, journalFiles, journalHeader, project, within } from './projects.ts';
import type { Project } from './projects.ts';
import { configuredTools, toolCatalog } from './tool-sources.ts';
import type { ToolConfig } from './tool-sources.ts';
import { LocalTranscriptSessions, TranscriptIndex } from './local-transcripts.ts';
import { directory, identifyToolDirectory, installedTools } from './tool-installation.ts';
import { defaultToolHome, discoverToolProjects } from './tool-project-discovery.ts';
import { configuredModel } from './tool-model.ts';
import { sessionTitle } from './turns.ts';
import type { SessionTitle, Turn } from './turns.ts';

type Input = { op: 'discover' | 'preview' | 'identify'; stateDir: string; codexHome?: string; tool?: Partial<ToolConfig>; folder?: string;
  tools?: Partial<ToolConfig>[]; projectId?: string; offset?: number; summaryOnly?: boolean };
type Row = { id: string; root: string; title?: string; updatedAt: string; file?: string; modelId?: string };
type PreviewSession = SessionTitle & { id: string; updatedAt: string; projectId: string; preview?: string };

function sortedProjects(roots: string[]) {
  return roots.map(project).sort((a, b) => b.root.length - a.root.length);
}

function location(id: string, input: Input, stored: ToolConfig[], openCodeDefault = 'http://127.0.0.1:4096') {
  const config = { ...stored.find((item) => item.id === id), ...(input.tools ?? []).find((item) => item.id === id),
    ...(input.tool?.id === id ? input.tool : {}) };
  if (id === 'opencode') return { url: openCodeOrigin(config.url || openCodeDefault) };
  const home = config.home || (id === 'codex' && input.codexHome) || defaultToolHome(id);
  if (!path.isAbsolute(home)) throw new Error('请选择绝对路径。');
  return { home };
}

function scopeChoices(projects: Project[], sharedProjects: Project[], previous: ToolConfig | undefined,
  mode: ToolConfig['projectMode'], sameLocation: boolean) {
  const choices = new Map((mode ? projects : [...sharedProjects, ...projects]).map(item => [item.id, item]));
  return [...choices.values(), ...(sameLocation ? previous?.projectIds ?? [] : [])
    .filter(id => !choices.has(id)).map(id => ({ id, unavailable: true }))];
}

export async function openCodeDefaultLocation(configRoot = path.join(process.env.XDG_CONFIG_HOME || path.join(homedir(), '.config'), 'opencode')) {
  const files = [path.join(configRoot, 'service.json'), process.env.OPENCODE_CONFIG,
    path.join(configRoot, 'opencode.jsonc'), path.join(configRoot, 'opencode.json')];
  for (const file of files) {
    if (!file || !path.isAbsolute(file)) continue;
    try {
      const errors: Array<{ error: number; offset: number; length: number }> = [];
      const config = parseJsonc(await readFile(file, 'utf8'), errors, { allowTrailingComma: true });
      if (!config || errors.length) continue;
      const service = path.basename(file) === 'service.json' ? config : config.server;
      if (!service) continue;
      if (typeof service.url === 'string') {
        try {
          const url = new URL(service.url);
          if (url.hostname === 'localhost') url.hostname = '127.0.0.1';
          return openCodeOrigin(url.href);
        } catch { /* try a local port setting instead */ }
      }
      if (!Number.isInteger(service.port) || service.port < 1 || service.port > 65535) continue;
      const host = service.hostname ?? '127.0.0.1';
      if (['127.0.0.1', 'localhost', '0.0.0.0'].includes(host)) return 'http://127.0.0.1:' + service.port;
      if (['::1', '[::1]', '::'].includes(host)) return 'http://[::1]:' + service.port;
    } catch { /* config is optional */ }
  }
  return 'http://127.0.0.1:4096';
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
  const rows: Row[] = id === 'codex' ? await codexRows(local.home!) : await openCodePreviewRows(local.url!);
  const roots = id === 'codex' ? (await discoverToolProjects({ id, enabled: true, home: local.home }, sortedProjects(remembered),
    rows.map(row => row.root)))
    .map((item) => item.root) : await canonical([...new Set(rows.map((item) => item.root))]);
  const projects = id === 'codex' ? sortedProjects([...new Set([...remembered, ...roots])]) : knownProjects(remembered, roots);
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
    updatedAt: row.updatedAt, projectId: owner.id, modelId: row.modelId }));
  const sample = ordered.find(({ owner }) => owner.id === selected);
  let preview: string | undefined;
  let modelId = sessions[0]?.modelId;
  if (id === 'codex' && ordered.length) {
    const newest = ordered[0];
    const logs = new LocalSessions(local.home!, projects.map((item) => item.root));
    await logs.refresh([...new Set([newest.row.file!, ...(sample ? [sample.row.file!] : [])])]);
    modelId = logs.session(newest.owner.id, newest.row.id)?.summary(undefined).modelId;
    if (sample) preview = excerpt(logs.session(sample.owner.id, sample.row.id)?.detail()?.turns);
  }
  if (sample) {
    const { row, owner } = sample;
    if (id === 'opencode') {
      const source = new OpenCodeSessions(local.url!, projects, process.env.CLOVERTAP_OPENCODE_USERNAME || 'opencode',
        process.env.CLOVERTAP_OPENCODE_PASSWORD);
      preview = excerpt(await source.previewTurns(owner.id, row.id));
    }
  }
  const used = new Set(sessions.map((session) => session.projectId));
  const codexRoots = new Set(roots);
  return { projects: projects.filter((p) => used.has(p.id) ||
    (id === 'codex' ? codexRoots.has(p.root) : roots.some(root => within(p.root, root)))), sessions, preview, modelId };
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
  return { projects: registered ? projects : projects.filter((p) => used.has(p.id) || groups.some(g => within(p.root, g.root))),
    registered, sessions, preview };
}

async function transcriptPreview(id: string, home: string, remembered: string[], selected?: string) {
  const index = new TranscriptIndex(id, home);
  const known = await discoverToolProjects({ id, enabled: true, home }, sortedProjects(remembered), undefined, index);
  const projects = sortedProjects([...new Set([...remembered, ...known.map((item) => item.root)])]);
  const source = new LocalTranscriptSessions(id, home, projects, index);
  await source.refresh();
  const sessions = source.list().sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.id.localeCompare(b.id));
  const sample = sessions.find((row) => row.projectId === selected);
  const preview = sample && excerpt((await source.detail(sample.projectId, sample.id, {}))?.turns);
  return { projects: known, sessions, preview };
}

export async function inspectTools(input: Input, installations = installedTools) {
  if (!input?.stateDir || !path.isAbsolute(input.stateDir)) throw new Error('缺少本机设置目录。');
  const stored = await configuredTools(input.stateDir);
  const endpoint = input.op !== 'preview' || input.tool?.id === 'opencode' ? await openCodeDefaultLocation() : undefined;
  if (input.op === 'identify') {
    if (typeof input.folder !== 'string') throw new Error('请选择工具的安装目录或数据目录。');
    const matches = await identifyToolDirectory(input.folder, input.tool?.id);
    return { tools: matches.map((match) => ({ ...toolCatalog.get(match.id), ...location(match.id, input, stored, endpoint), ...match,
      status: match.executable ? 'found' : 'import' })) };
  }
  if (input.op === 'discover') {
    const installed = await installations();
    const tools = await Promise.all(Array.from(toolCatalog.values(), async ({ id, name, kind, capabilities }) => {
      const local = location(id, input, stored, endpoint);
      const executable = installed.get(id);
      const running = local.url && await openCodePreviewRows(local.url, true).then(() => true, () => false);
      return executable || running ? { id, name, kind, capabilities, status: 'found', ...local,
        ...(executable ? { executable } : {}) } : undefined;
    }));
    return { tools: tools.filter((item): item is NonNullable<typeof item> => Boolean(item)) };
  }
  const id = input.tool?.id;
  if (input.op !== 'preview' || !id || !toolCatalog.has(id)) throw new Error('请选择已支持的工具。');
  const remembered = await rememberedRoots(input.stateDir);
  const sharedProjects = sortedProjects(remembered);
  try {
    const local = location(id, input, stored, endpoint);
    if (local.home && input.tool?.home && !await directory(local.home)) throw new Error();
    const selected = input.summaryOnly === true ? undefined : input.projectId;
    const data = id === 'deepseek-harness' ? await harnessPreview(local.home!, remembered, selected)
      : id === 'codex' || id === 'opencode' ? await fileOrApiPreview(id, local, remembered, selected)
      : await transcriptPreview(id, local.home!, remembered, selected);
    const counts = new Map<string, number>();
    for (const row of data.sessions) {
      counts.set(row.projectId, (counts.get(row.projectId) ?? 0) + 1);
    }
    const registered = 'registered' in data && data.registered;
    const previous = stored.find(item => item.id === id);
    const previousLocation = previous && location(id, { ...input, tool: undefined }, stored, endpoint);
    const sameLocation = previousLocation?.url === local.url &&
      (process.platform === 'win32' ? previousLocation?.home?.toLowerCase() === local.home?.toLowerCase() :
        previousLocation?.home === local.home);
    const scopeMode = registered ? 'workspaces' : !previous || previous.projectMode === 'discovered' ||
      (id === 'qoder' || id === 'workbuddy' || id === 'antigravity') ? 'discovered' : undefined;
    const scopeProjects = scopeChoices(data.projects, sharedProjects, previous, scopeMode,
      sameLocation && (previous?.projectMode === 'workspaces') === registered);
    const sampleProjectId = input.projectId && data.projects.some(p => p.id === input.projectId)
      ? input.projectId : registered ? data.projects[0]?.id : data.sessions[0]?.projectId ?? data.projects[0]?.id;
    const newest = data.sessions[0];
    const configured = !newest ? await configuredModel(id, local.home) : undefined;
    const displayed = ('modelId' in data && data.modelId) || newest?.modelId || configured?.modelId;
    const model = typeof displayed === 'string' ? { modelId: displayed, modelSource: configured ? 'configured' : 'recent' } : {};
    const info = { id, status: counts.size ? 'ready' : 'empty', sharedProjects, sampleProjectId, scopeMode, scopeProjects,
      ...model,
      projects: data.projects.map((item) => ({ ...item, sessionCount: counts.get(item.id) ?? 0 })),
      sessionCount: data.sessions.length };
    if (input.summaryOnly === true) {
      return { id, status: info.status, sharedProjects, scopeMode, scopeProjects, projects: info.projects, sessionCount: info.sessionCount,
        ...model,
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
