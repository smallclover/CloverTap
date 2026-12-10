import { execFile } from 'node:child_process';
import { constants } from 'node:fs';
import { lstat, open, opendir, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import { within } from './projects.ts';

const exec = promisify(execFile);
const definitions: Record<string, { names: RegExp; aliases: string[]; folders: string[] }> = {
  codex: { names: /^(?:OpenAI[ .-])?Codex$/i, aliases: ['codex'], folders: ['Codex', 'OpenAI/Codex'] },
  opencode: { names: /^(?:ai\.opencode\.desktop|OpenCode(?: Desktop)?)$/i, aliases: ['opencode'],
    folders: ['OpenCode', 'ai.opencode.desktop'] },
  'deepseek-harness': { names: /^(?:DeepSeek[ -]Harness|dsh)$/i, aliases: ['dsh', 'deepseek-harness', 'DeepSeek Harness'],
    folders: ['DeepSeek Harness', 'deepseek-harness', 'DeepSeek'] },
  qoder: { names: /^Qoder(?: IDE| Launcher| CLI)?$/i, aliases: ['Qoder IDE', 'qoder', 'Qoder Launcher'],
    folders: ['Qoder IDE', 'Qoder', 'Qoder/Qoder Launcher', 'Qoder Launcher'] },
  workbuddy: { names: /^(?:Tencent )?Work\s?Buddy$/i, aliases: ['WorkBuddy', 'Work Buddy'],
    folders: ['WorkBuddy', 'Tencent/WorkBuddy'] },
  antigravity: { names: /^(?:Google )?Antigravity(?: IDE| App)?$/i, aliases: ['Antigravity', 'Antigravity IDE', 'Antigravity App'],
    folders: ['Antigravity', 'Antigravity IDE', 'Google/Antigravity', 'Google/Antigravity IDE'] },
};

const file = async (candidate: string) => (await stat(candidate).catch(() => undefined))?.isFile() ?? false;
export const directory = async (candidate: string) => (await stat(candidate).catch(() => undefined))?.isDirectory() ?? false;
const localDirectory = async (folder: string) => (await lstat(folder).catch(() => undefined))?.isDirectory() ?? false;
const localFile = async (candidate: string) => (await lstat(candidate).catch(() => undefined))?.isFile() ?? false;

async function entries(folder: string) {
  if (!await localDirectory(folder)) return [];
  const dir = await opendir(folder).catch(() => undefined);
  if (!dir) return [];
  const result = [];
  try {
    for await (const entry of dir) {
      result.push(entry);
      if (result.length === 256) break;
    }
  } catch { /* directory may be replaced while the view is open */ }
  return result;
}

// The registration and shortcut can outlive the application. Validate the target
// against known executable names and require that it still exists.
const windowsRegistrations = String.raw`
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new()
$match = 'Codex|OpenCode|DeepSeek[ -]Harness|Qoder|Work\s?Buddy|Antigravity'
$roots = @('HKCU:\Software\Microsoft\Windows\CurrentVersion',
  'HKLM:\Software\Microsoft\Windows\CurrentVersion', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion')
$rows = @(
  foreach ($root in $roots) {
    Get-ChildItem "$root\Uninstall" | ForEach-Object { Get-ItemProperty $_.PSPath } |
      Where-Object DisplayName -match $match | ForEach-Object {
        @{ name=$_.DisplayName; folder=$_.InstallLocation; target=$_.DisplayIcon }
      }
    Get-ChildItem "$root\App Paths" | Where-Object PSChildName -match $match | ForEach-Object {
      @{ name=$_.PSChildName; target=$_.GetValue('') }
    }
  }
  $shell = New-Object -ComObject WScript.Shell
  foreach ($place in @('Programs','CommonPrograms','DesktopDirectory','CommonDesktopDirectory')) {
    $folder = [Environment]::GetFolderPath($place)
    if ($folder) {
      Get-ChildItem -LiteralPath $folder -Recurse -Filter '*.lnk' -File | Where-Object BaseName -match $match |
        ForEach-Object { @{ name=$_.BaseName; target=$shell.CreateShortcut($_.FullName).TargetPath } }
    }
  }
  Get-AppxPackage -Name 'OpenAI.Codex' | ForEach-Object {
    @{ name=$_.Name; target=Join-Path $_.InstallLocation 'app\resources\codex.exe' }
  }
)
ConvertTo-Json -InputObject $rows -Compress
`;

type Registration = { name?: string; folder?: string; target?: string };
async function registrations(): Promise<Registration[]> {
  if (process.platform !== 'win32') return [];
  const powershell = path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  try {
    const { stdout } = await exec(powershell, ['-NoProfile', '-NonInteractive', '-EncodedCommand',
      Buffer.from(windowsRegistrations, 'utf16le').toString('base64')], { timeout: 6500, windowsHide: true });
    const rows = JSON.parse(stdout.trim());
    return Array.isArray(rows) ? rows : [];
  } catch { return []; }
}

function executable(id: string, target: string) {
  const ext = path.extname(target);
  return /^\.(exe|cmd|bat|ps1)$/i.test(ext) &&
    definitions[id].aliases.some((name) => name.toLowerCase() === path.basename(target, ext).toLowerCase());
}

function localPath(value: string | undefined) {
  return value && path.isAbsolute(value) && !value.startsWith('\\\\') ? value : undefined;
}

async function executableIn(id: string, folders: string[]) {
  const extensions = process.platform === 'win32' ? ['.exe', '.cmd', '.bat', '.ps1'] : [''];
  const candidates = folders.filter(localPath).flatMap(folder =>
    definitions[id].aliases.flatMap(name => extensions.map(ext => path.join(folder, name + ext))));
  const present = await Promise.all(candidates.map(async candidate => await file(candidate) ? candidate : undefined));
  return present.find(Boolean);
}

export async function installedTools() {
  const registered = await registrations();
  const env = process.env;
  const roots = [env.LOCALAPPDATA, env.ProgramFiles, env['ProgramFiles(x86)']].filter((root): root is string => Boolean(localPath(root)));
  if (localPath(env.LOCALAPPDATA)) roots.push(path.join(env.LOCALAPPDATA!, 'Programs'));
  const commandPath = (env.PATH || '').split(path.delimiter).map((folder) => folder.replace(/^"|"$/g, ''));
  if (localPath(env.APPDATA)) commandPath.push(path.join(env.APPDATA!, 'npm'));
  const found = await Promise.all(Object.entries(definitions).map(async ([id, def]) => {
    for (const row of registered) {
      if (typeof row.name !== 'string' || !def.names.test(row.name.replace(/\.exe$/i, ''))) continue;
      const target = localPath(row.target?.replace(/,\s*-?\d+$/, '').replace(/^"|"$/g, ''));
      if (target && executable(id, target) && await file(target)) return [id, target] as const;
      const folder = localPath(row.folder?.replace(/^"|"$/g, ''));
      const installed = folder && await executableIn(id, [folder]);
      if (installed) return [id, installed] as const;
    }
    const candidate = await executableIn(id, [...commandPath, ...roots.flatMap(root => def.folders.map(folder => path.join(root, folder)))]);
    return [id, candidate] as const;
  }));
  return new Map(found.filter((entry): entry is readonly [string, string] => Boolean(entry[1])));
}

async function hasSessionFile(folder: string, pattern: RegExp, depth: number): Promise<boolean> {
  const queue = [{ folder, depth }];
  for (let index = 0; index < queue.length && index < 256; index++) {
    const node = queue[index];
    for (const item of await entries(node.folder)) {
      if (item.isFile() && pattern.test(item.name)) return true;
      if (node.depth && item.isDirectory()) queue.push({ folder: path.join(node.folder, item.name), depth: node.depth - 1 });
    }
  }
  return false;
}

async function header(root: string, candidate: string, size: number) {
  const original = await lstat(candidate).catch(() => undefined);
  if (!original?.isFile()) return undefined;
  const resolved = await realpath(candidate).catch(() => undefined);
  if (!resolved || !within(root, resolved)) return undefined;
  const handle = await open(candidate, constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0)).catch(() => undefined);
  if (!handle) return undefined;
  try {
    const identity = await handle.stat();
    if (!identity.isFile() || identity.dev !== original.dev || identity.ino !== original.ino ||
        resolved !== await realpath(candidate)) return undefined;
    const bytes = Buffer.alloc(size);
    const { bytesRead } = await handle.read(bytes, 0, size, 0);
    return bytes.subarray(0, bytesRead).toString('utf8');
  } catch { return undefined; }
  finally { await handle.close(); }
}

const sqlite = async (root: string, candidate: string) => await header(root, candidate, 16) === 'SQLite format 3\0';

async function transcriptMarkers(root: string, projects: string, ids: Set<string>) {
  let inspected = 0;
  for (const bucket of await entries(projects)) {
    if (!bucket.isDirectory()) continue;
    const project = path.join(projects, bucket.name);
    for (const location of [path.join(project, 'transcript'), project]) {
      for (const item of await entries(location)) {
        if (!item.isFile() || !/^[\w-]{1,128}\.jsonl$/.test(item.name)) continue;
        if (++inspected > 24 || ids.has('qoder') && ids.has('workbuddy')) return;
        const data = await header(root, path.join(location, item.name), 64 * 1024);
        const session = path.basename(item.name, '.jsonl');
        for (const line of (data ?? '').replace(/^\uFEFF/, '').split('\n', 12)) {
          let row;
          try { row = JSON.parse(line); } catch { continue; }
          if (row?.sessionId !== session) continue;
          if ((row.type === 'workspace-directories' && Array.isArray(row.directories)) ||
              (row.type === 'runtime-config' && typeof row.model === 'string' && ('generation' in row || 'contextWindow' in row)) ||
              (row.message?.role === row.type && ['user', 'assistant'].includes(row.type) &&
                ('businessIdentity' in row || 'businessModelKey' in row || 'requestTokenAnchor' in row))) ids.add('qoder');
          if ((row.type === 'ai-title' && typeof row.aiTitle === 'string') ||
              (row.type === 'message' && ['user', 'assistant'].includes(row.role) && typeof row.id === 'string' &&
                row.providerData && typeof row.providerData === 'object' && ('status' in row || 'parentId' in row))) ids.add('workbuddy');
        }
      }
    }
  }
}

async function antigravityMarkers(root: string, home: string) {
  return await localDirectory(home) &&
    (await localDirectory(path.join(home, 'brain')) ||
      await localFile(path.join(home, 'antigravity_state.pbtxt')) ||
      await sqlite(root, path.join(home, 'conversation_summaries.db')));
}

// Historic data is accepted only when the user explicitly chooses its directory.
async function dataMarkers(root: string, home: string) {
  const ids = new Set<string>();
  const name = path.basename(home).toLowerCase();
  if (await localFile(path.join(home, '.codex-global-state.json')) || await localFile(path.join(home, 'session_index.jsonl')) ||
      await hasSessionFile(path.join(home, 'sessions'), /^rollout-.*\.jsonl$/, 4)) ids.add('codex');
  if ((await localDirectory(path.join(home, 'storages')) && await localFile(path.join(home, 'storages', 'workspace.json'))) ||
      await hasSessionFile(path.join(home, 'sessions'), /^session\.v\d+\.jsonl$/, 3)) ids.add('deepseek-harness');
  if (await antigravityMarkers(root, home)) ids.add('antigravity');
  if (name === '.gemini') {
    for (const edition of ['antigravity', 'antigravity-ide']) {
      if (await antigravityMarkers(root, path.join(home, edition))) ids.add('antigravity');
    }
  }
  const projects = path.join(home, 'projects');
  if (await localFile(path.join(home, '.qoder-app-status.json')) ||
      name === '.qoder' && await localDirectory(projects)) ids.add('qoder');
  if (await sqlite(root, path.join(home, 'workbuddy.db')) ||
      name === '.workbuddy' && await localDirectory(projects)) ids.add('workbuddy');
  await transcriptMarkers(root, projects, ids);
  return ids;
}

export async function identifyToolDirectory(folder: string, preferred?: string) {
  if (!localPath(folder) || !await localDirectory(folder)) return [];
  const canonical = await realpath(folder);
  const candidates = [canonical, path.join(canonical, 'data'), path.join(canonical, 'user-data')];
  const options: { id: string; home?: string; executable?: string }[] = [];
  const addHome = (id: string, home: string) => {
    if (!options.some(item => item.id === id)) options.push({ id, home });
  };
  const name = path.basename(canonical).toLowerCase();
  const parent = path.dirname(canonical);
  if (name === 'sessions') {
    if (await hasSessionFile(canonical, /^rollout-.*\.jsonl$/, 4)) addHome('codex', parent);
    if (await hasSessionFile(canonical, /^session\.v\d+\.jsonl$/, 3)) addHome('deepseek-harness', parent);
  } else if (name === 'projects') {
    const ids = new Set<string>();
    const parentName = path.basename(parent).toLowerCase();
    if (parentName === '.qoder' || parentName === '.workbuddy') ids.add(parentName.slice(1));
    await transcriptMarkers(canonical, canonical, ids);
    for (const id of ids) addHome(id, parent);
  } else if (name === 'brain' && /^(?:antigravity|antigravity-ide)$/i.test(path.basename(parent))) {
    addHome('antigravity', parent);
  }
  for (const home of candidates) {
    if (!await localDirectory(home)) continue;
    for (const id of await dataMarkers(canonical, home)) addHome(id, home);
    const installed = await Promise.all(Object.keys(definitions).map(async (id) =>
      [id, await executableIn(id, [home, path.join(home, 'bin'), path.join(home, 'resources'), path.join(home, 'Qoder Launcher')])] as const));
    for (const [id, executable] of installed) {
      if (executable && !options.some(item => item.id === id)) options.push({ id, executable });
    }
  }
  if (!options.length && preferred) {
    // Editing explicitly named sources supports empty custom data homes.
    const marker = preferred === 'codex' || preferred === 'deepseek-harness' ? 'sessions' :
      preferred === 'antigravity' ? 'brain' : 'projects';
    if (preferred !== 'opencode' && await localDirectory(path.join(canonical, marker))) options.push({ id: preferred, home: canonical });
  }
  return options;
}
