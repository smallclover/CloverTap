import { readFile, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { LocalSessions, tool as codexTool } from './codex-log.ts';
import { DeepSeekHarnessSessions, deepSeekTool, discoverDeepSeekGroups } from './deepseek-harness.ts';
import { OpenCodeSessions, openCodeOrigin, openCodeTool } from './opencode.ts';
import type { Project } from './projects.ts';
import { within } from './projects.ts';

const capabilities = { history: true, images: true, activity: true, completion: true };
export const toolCatalog = new Map([
  [codexTool.id, { ...codexTool, kind: 'directory', capabilities }],
  [openCodeTool.id, { ...openCodeTool, kind: 'api', capabilities }],
  [deepSeekTool.id, { ...deepSeekTool, kind: 'directory', capabilities: deepSeekTool.capabilities }],
]);

export type ToolConfig = { id: string; enabled: boolean; home?: string; url?: string; projectIds?: string[];
  projectMode?: 'workspaces' };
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
      if (entry.projectMode !== undefined && (entry.id !== deepSeekTool.id ||
          entry.projectMode !== 'workspaces' || !Array.isArray(entry.projectIds))) throw new Error();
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
  readonly logs: LocalSessions;
  readonly excludedRoots: string[];
  status: 'indexing' | 'ready' | 'unavailable' = 'indexing';
  constructor(home: string, projects: Project[], selected?: string[]) {
    this.logs = new LocalSessions(home, projects.map(({ root }) => root));
    this.excludedRoots = projects.filter(({ id }) => selected && !selected.includes(id)).map(({ root }) => root);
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

export function createSource(config: ToolConfig, projects: Project[]) {
  switch (config.id) {
    case 'codex': return new CodexSource(config.home || codexHome(), projects, config.projectIds);
    case 'opencode': return new OpenCodeSessions(config.url!, projects, process.env.CLOVERTAP_OPENCODE_USERNAME || 'opencode',
      process.env.CLOVERTAP_OPENCODE_PASSWORD);
    case 'deepseek-harness': return new DeepSeekHarnessSessions(config.home || harnessHome(), projects,
      { registryGroups: config.projectMode === 'workspaces' });
    default: throw new Error('尚未支持这个工具。');
  }
}

export async function configureSource(config: ToolConfig, projects: Project[]) {
  // Resolve ownership against *all* global roots before filtering so a disabled nested
  // project can never be reassigned to a selected parent.
  const registered = config.projectMode === 'workspaces';
  const home = config.home || harnessHome();
  const selected = (options: Project[]) => options.filter(({ id }) => !config.projectIds || config.projectIds.includes(id));
  let scope = registered ? [] : selected(projects);
  let allowed = new Set(scope.map(({ id }) => id));
  let source = createSource(config, registered ? scope : projects);
  let lastStamp: string | undefined;
  async function updateScope() {
    if (!registered) return;
    const registry = path.join(home, 'storages', 'workspace.json');
    const stamp = await stat(registry, { bigint: true }).then(s => [s.ino, s.mtimeNs, s.size].join(':'), () => '');
    if (stamp === lastStamp) return;
    // An editor may replace its registry while it is being read. Keep the last
    // scope metadata and let the adapter reject reads until the registry is valid.
    if (!stamp) return;
    const groups = await discoverDeepSeekGroups(home).catch(() => undefined);
    if (!groups) return;
    const next = selected(groups.filter(g => g.kind !== 'directory'));
    if (JSON.stringify(next) !== JSON.stringify(scope)) {
      scope = next;
      allowed = new Set(scope.map(({ id }) => id));
      source = createSource(config, scope);
    }
    lastStamp = stamp;
  }
  await updateScope();
  let pending: Promise<void> | undefined;
  const refresh = () => pending ??= updateScope().then(() => source.refresh()).finally(() => { pending = undefined; });
  const list = () => source.status === 'ready' ? source.list().filter((item) => item.projectId && allowed.has(item.projectId)) : [];
  const { kind, ...tool } = toolCatalog.get(config.id)!;
  return { get source() { return source; }, get allowed() { return allowed; }, list, refresh,
    get tool() { return config.projectIds ? { ...tool, projectIds: [...allowed] } : tool; },
    get localProjects() { return registered ? scope : []; },
    interval: config.id === 'codex' ? 500 : 2000 };
}
