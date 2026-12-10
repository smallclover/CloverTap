import { homedir } from 'node:os';
import path from 'node:path';
import { discoverDeepSeekGroups } from './deepseek-harness.ts';
import { discoverTranscriptProjects, transcriptHome } from './local-transcripts.ts';
import type { TranscriptIndex } from './local-transcripts.ts';
import { openCodePreviewRows } from './opencode.ts';
import { canonical, codexDesktopRoots, discoverProjects, project, within } from './projects.ts';
import type { Project } from './projects.ts';
import type { ToolConfig } from './tool-sources.ts';

const pathForHome = (folder: string) => path.join(homedir(), folder);

export function defaultToolHome(id: string) {
  if (id === 'codex') return process.env.CODEX_HOME || pathForHome('.codex');
  if (id === 'deepseek-harness') return process.env.DSH_HOME || pathForHome('.dsh');
  return transcriptHome(id);
}

export async function discoverToolProjects(config: ToolConfig, remembered: Project[], journalRoots?: string[],
  index?: TranscriptIndex): Promise<Project[]> {
  const home = config.home || defaultToolHome(config.id);
  let roots: string[];
  let registered = new Set<string>();
  if (config.id === 'codex') {
    const desktop = codexDesktopRoots(home);
    roots = await discoverProjects(home, [], journalRoots, desktop);
    registered = new Set((await desktop).map(root => project(root).id));
  }
  else if (config.id === 'opencode') roots = (await openCodePreviewRows(config.url!)).map((row) => row.root);
  else if (config.id === 'deepseek-harness') {
    roots = (await discoverDeepSeekGroups(home)).filter((group) => group.kind === 'directory').map((group) => group.root);
  } else {
    // These adapters validate removed paths and use an explicit workspace identity.
    return discoverTranscriptProjects(config.id, home, index);
  }
  const existing = [...remembered].sort((a, b) => b.root.length - a.root.length);
  const owners = [...existing, ...roots.filter(root => registered.has(project(root).id)).map(project)]
    .sort((a, b) => b.root.length - a.root.length);
  const projects = (await canonical(roots)).map((root) => {
    const candidate = project(root);
    return registered.has(candidate.id) ? candidate : owners.find((item) => within(item.root, root)) ?? candidate;
  });
  return [...new Map(projects.map((item) => [item.id, item])).values()];
}
