import { readFile, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { LocalSessions, tool as codexTool } from './codex-log.ts';
import { DeepSeekHarnessSessions, deepSeekTool, discoverDeepSeekGroups } from './deepseek-harness.ts';
import { OpenCodeSessions, openCodeOrigin, openCodeTool } from './opencode.ts';
import type { Project } from './projects.ts';
import { within } from './projects.ts';
import { LocalTranscriptSessions, TranscriptIndex, transcriptHome, transcriptTools } from './local-transcripts.ts';
import { discoverToolProjects } from './tool-project-discovery.ts';
import { configuredModel, toolModel } from './tool-model.ts';

const capabilities = { history: true, images: true, activity: true, completion: true };
export const toolCatalog = new Map([
  [codexTool.id, { ...codexTool, kind: 'directory', capabilities }],
  [openCodeTool.id, { ...openCodeTool, kind: 'api', capabilities }],
  [deepSeekTool.id, { ...deepSeekTool, kind: 'directory', capabilities: deepSeekTool.capabilities }],
  ...transcriptTools.map(tool => [tool.id, { ...tool, kind: 'directory' }] as const),
]);

export type ToolConfig = { id: string; enabled: boolean; home?: string; url?: string; projectIds?: string[];
  projectMode?: 'workspaces' | 'discovered' };
export const codexHome = () => process.env.CODEX_HOME || path.join(homedir(), '.codex');
export const harnessHome = () => process.env.DSH_HOME || path.join(homedir(), '.dsh');

export async function configuredTools(state: string, legacyOpenCode?: string): Promise<ToolConfig[]> {
  let raw: string;
  try { raw = await readFile(path.join(state, 'tools.json'), 'utf8'); }
  catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    const tools: ToolConfig[] = [{ id: 'codex', enabled: true }];
    if (legacyOpenCode) tools.push({ id: 'opencode', enabled: true, url: openCodeOrigin(legacyOpenCode) });
    return tools;
  }
  try {
    const data = JSON.parse(raw.replace(/^\uFEFF/, ''));
    if (data?.version !== 1 || !Array.isArray(data.tools)) throw new Error();
    const seen = new Set<string>();
    return data.tools.map((entry: ToolConfig) => {
      const descriptor = toolCatalog.get(entry?.id);
      if (!descriptor || typeof entry.enabled !== 'boolean' || seen.has(entry.id)) throw new Error();
      seen.add(entry.id);
      const setting = descriptor.kind === 'api' ? 'url' : 'home';
      if (Object.keys(entry).some((key) => !['id', 'enabled', 'projectIds', 'projectMode', setting].includes(key))) throw new Error();
      if (entry.projectMode !== undefined && entry.projectMode !== 'discovered' &&
          !(entry.id === deepSeekTool.id && entry.projectMode === 'workspaces')) throw new Error();
      if (entry.projectIds !== undefined && (!Array.isArray(entry.projectIds) ||
          !entry.projectIds.every((id) => typeof id === 'string' && /^[a-f0-9]{24}$/.test(id)))) throw new Error();
      if (setting === 'url' && (entry.enabled || entry.url !== undefined)) {
        if (typeof entry.url !== 'string') throw new Error();
        entry.url = openCodeOrigin(entry.url);
      }
      if (entry.home !== undefined && (typeof entry.home !== 'string' || !path.isAbsolute(entry.home))) throw new Error();
      return entry;
    });
  } catch { throw new Error('tools.json 格式不正确，请在电脑端检查工具设置。'); }
}

export class CodexSource {
  logs: LocalSessions;
  excludedRoots: string[];
  status: 'indexing' | 'ready' | 'unavailable' = 'indexing';
  constructor(home: string, projects: Project[], selected?: string[]) {
    this.logs = new LocalSessions(home, projects.map(({ root }) => root));
    this.excludedRoots = projects.filter(({ id }) => selected && !selected.includes(id)).map(({ root }) => root);
  }
  replaceIndex(next: CodexSource) {
    next.logs.remoteHistory = this.logs.remoteHistory;
    next.logs.followupIssues = this.logs.followupIssues;
    this.status = 'indexing';
    this.logs = next.logs;
    this.excludedRoots = next.excludedRoots;
  }
  async refresh() {
    try { await this.logs.refresh(); this.status = 'ready'; }
    catch { this.status = 'unavailable'; }
  }
  list() { return this.logs.list(); }
  detail(project: string, id: string, cursor: { after?: string; before?: string; around?: string }) {
    return this.logs.session(project, id)?.detail(cursor.after, cursor.before, cursor.around);
  }
  activity(project: string, id: string) { return this.logs.session(project, id)?.activity(); }
  directory(project: string, id: string, before?: number) { return this.logs.session(project, id)?.directory(before); }
  attachment(project: string, id: string, image: string, original: boolean) {
    const root = this.logs.projects.find((item) => item.id === project)?.root;
    const nested = this.excludedRoots.filter((excluded) => root && within(root, excluded));
    return this.logs.attachment(project, id, image, original, nested);
  }
}

export function createSource(config: ToolConfig, projects: Project[], index?: TranscriptIndex) {
  switch (config.id) {
    case 'codex': return new CodexSource(config.home || codexHome(), projects, config.projectIds);
    case 'opencode': return new OpenCodeSessions(config.url!, projects, process.env.CLOVERTAP_OPENCODE_USERNAME || 'opencode',
      process.env.CLOVERTAP_OPENCODE_PASSWORD);
    case 'deepseek-harness': return new DeepSeekHarnessSessions(config.home || harnessHome(), projects,
      { registryGroups: config.projectMode === 'workspaces' });
    case 'qoder': case 'workbuddy': case 'antigravity':
      return new LocalTranscriptSessions(config.id, config.home || transcriptHome(config.id), projects, index, config.projectIds);
    default: throw new Error('尚未支持这个工具。');
  }
}

export async function configureSource(config: ToolConfig, projects: Project[]) {
  // Resolve ownership against *all* global roots before filtering so a disabled nested
  // project can never be reassigned to a selected parent.
  let registered = config.projectMode === 'workspaces';
  const dynamic = !!config.projectMode;
  const home = config.home || harnessHome();
  const selected = (options: Project[]) => options.filter(({ id }) => !config.projectIds || config.projectIds.includes(id));
  let scope = dynamic ? [] : selected(projects);
  let allowed = new Set(scope.map(({ id }) => id));
  const index = transcriptTools.some(t => t.id === config.id) ?
    new TranscriptIndex(config.id, config.home || transcriptHome(config.id)) : undefined;
  let source = createSource(config, dynamic ? [] : projects, index);
  let lastStamp: string | undefined;
  let ownershipKey: string | undefined;
  let scopeVersion = 0;
  let nextDiscovery = 0;
  let defaultModel: Awaited<ReturnType<typeof configuredModel>>;
  let nextModelCheck = 0;
  async function updateScope() {
    let options: Project[];
    let stamp: string | undefined;
    if (config.id === deepSeekTool.id && (registered || !config.projectIds)) {
      const registry = path.join(home, 'storages', 'workspace.json');
      stamp = await stat(registry, { bigint: true }).then(s => [s.ino, s.mtimeNs, s.size].join(':'), () => undefined);
      if (stamp) registered = true;
    }
    if (registered) {
      if (stamp && stamp === lastStamp) return;
      const groups = stamp ? await discoverDeepSeekGroups(home) : [];
      options = groups.filter(group => group.kind !== 'directory');
    } else options = await discoverToolProjects(config, projects, undefined, index);
    const owners = registered ? options : [...new Map([...projects, ...options].map(p => [p.id, p])).values()]
      .sort((a, b) => b.root.length - a.root.length || a.id.localeCompare(b.id));
    const selectedOptions = selected(options);
    const ids = selectedOptions.map(p => p.id).sort();
    const key = JSON.stringify([registered, owners, ids]);
    if (key !== ownershipKey) {
      scopeVersion++;
      const next = createSource({ ...config, projectIds: ids, projectMode: registered ? 'workspaces' : 'discovered' }, owners, index);
      if (source instanceof CodexSource && next instanceof CodexSource) source.replaceIndex(next);
      else source = next;
      ownershipKey = key;
    }
    scope = selectedOptions;
    allowed = new Set(ids);
    lastStamp = stamp;
  }
  let pending: Promise<void> | undefined;
  const refresh = (scheduled = false) => pending ??= (async () => {
    if (dynamic && (!scheduled || Date.now() >= nextDiscovery)) {
      try { await updateScope(); }
      catch { scopeVersion++; scope = []; allowed.clear(); lastStamp = undefined; source.status = 'unavailable'; return; }
      nextDiscovery = Date.now() + 5000;
    }
    if (!scheduled || Date.now() >= nextModelCheck) {
      const home = config.home || (config.id === 'codex' ? codexHome() : config.id === 'qoder' ? transcriptHome('qoder') : undefined);
      const next = await configuredModel(config.id, home);
      // An unrelated edit must not move an unchanged default ahead of an idle session.
      if (next?.modelId !== defaultModel?.modelId) defaultModel = next;
      nextModelCheck = Date.now() + 5000;
    }
    await source.refresh();
  })().finally(() => { pending = undefined; });
  const list = () => source.status === 'ready' ? source.list().filter((item) => item.projectId && allowed.has(item.projectId)) : [];
  const { kind, ...tool } = toolCatalog.get(config.id)!;
  return { get source() { return source; }, get allowed() { return allowed; }, get scopeVersion() { return scopeVersion; }, list, refresh,
    get model() { return toolModel(list(), allowed.size || (dynamic && !config.projectIds) ? defaultModel : undefined); },
    get tool() { return dynamic || config.projectIds ? { ...tool, projectIds: [...allowed] } : tool; },
    get localProjects() { return dynamic ? scope : []; },
    interval: config.id === 'codex' ? 500 : 2000 };
}
