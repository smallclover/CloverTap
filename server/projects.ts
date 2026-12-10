import { createHash } from 'node:crypto';
import { mkdir, open, readdir, readFile, realpath, rename, rm, stat, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { createInterface } from 'node:readline/promises';

export type Project = { id: string; name: string; parent: string; root: string };
const key = (value: string) => process.platform === 'win32' ? value.toLowerCase() : value;

export function within(root: string, candidate: string): boolean {
  const relative = path.relative(root, candidate);
  return !path.isAbsolute(relative) && relative !== '..' && !relative.startsWith(`..${path.sep}`);
}

export function project(root: string): Project {
  const name = path.basename(root) || root;
  return { root, name, parent: path.basename(path.dirname(root)),
    id: createHash('sha256').update(key(root)).digest('hex').slice(0, 24) };
}

export async function journalFiles(home: string): Promise<string[]> {
  try {
    const entries = await readdir(path.join(home, 'sessions'), { recursive: true, withFileTypes: true });
    return entries.filter((item) => item.isFile() && /^rollout-.*\.jsonl$/.test(item.name))
      .map((item) => path.join(item.parentPath, item.name));
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code !== 'ENOENT') throw err;
    return [];
  }
}

export async function journalHeader(file: string): Promise<{ root: string; id: string } | undefined> {
  try {
    const handle = await open(file, 'r');
    try {
      const chunk = Buffer.alloc(16 * 1024);
      const parts: Buffer[] = [];
      while (parts.length < 256) {
        const { bytesRead } = await handle.read(chunk, 0, chunk.length, null);
        if (!bytesRead) break;
        const bytes = chunk.subarray(0, bytesRead);
        const end = bytes.indexOf(10);
        parts.push(Buffer.from(end < 0 ? bytes : bytes.subarray(0, end)));
        if (end >= 0) break;
      }
      const row = JSON.parse(Buffer.concat(parts).toString('utf8'));
      const meta = row?.payload;
      if (row?.type === 'session_meta' && typeof meta?.source !== 'object' &&
          meta?.thread_source !== 'guardian_review' && meta?.thread_source !== 'clovertap_text_sample' &&
          typeof meta?.cwd === 'string' && typeof meta.id === 'string' && /^[\w-]{1,128}$/.test(meta.id)) {
        return { root: meta.cwd, id: meta.id };
      }
    } finally {
      await handle.close();
    }
  } catch { /* incomplete or removed journal */ }
}

export async function canonical(values: unknown[]): Promise<string[]> {
  const roots = new Map<string, string>();
  for (const value of values) {
    if (typeof value !== 'string' || !path.isAbsolute(value)) continue;
    try {
      const full = await realpath(value);
      if ((await stat(full)).isDirectory()) roots.set(key(full), full);
    } catch { /* a historic project's directory may have moved */ }
  }
  return [...roots.values()];
}

export async function codexDesktopRoots(home: string): Promise<string[]> {
  try {
    const data = JSON.parse(await readFile(path.join(home, '.codex-global-state.json'), 'utf8'));
    const desktop = Object.values(data['local-projects'] ?? {}).flatMap((item) =>
      Array.isArray((item as { rootPaths?: unknown[] })?.rootPaths) ? (item as { rootPaths: unknown[] }).rootPaths : []);
    return canonical(desktop);
  } catch { return []; /* local logs are the independent discovery source */ }
}

export async function discoverProjects(home: string, previous: string[], journalRoots?: string[],
  desktop = codexDesktopRoots(home)): Promise<string[]> {
  const known = await canonical([...previous, ...await desktop]);
  const candidates: unknown[] = journalRoots ?? [];
  if (!journalRoots) {
    const files = await journalFiles(home);
    for (let start = 0; start < files.length; start += 8) {
      candidates.push(...(await Promise.all(files.slice(start, start + 8).map(journalHeader))).map((row) => row?.root));
    }
  }
  const historic = (await canonical(candidates)).filter((candidate) => !known.some((root) => within(root, candidate)));
  return [...known, ...historic].sort((a, b) => a.localeCompare(b, 'zh-CN'));
}

export async function selectProjects(home: string, state: string, explicit: string[] | undefined, choose: boolean) {
  const file = path.join(state, 'projects.json');
  let remembered: string[] | undefined;
  try {
    const data = JSON.parse(await readFile(file, 'utf8'));
    if (!Array.isArray(data.roots) || !data.roots.every((root: unknown) => typeof root === 'string')) {
      throw new Error('项目共享设置格式不正确。');
    }
    remembered = data.roots;
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code !== 'ENOENT') throw err;
  }
  let roots = explicit ? await canonical(explicit.map((root) => path.resolve(root))) : remembered;
  if (explicit && !roots?.length) throw new Error('指定的项目目录不可用。');
  if (!explicit && (choose || !roots)) {
    if (!process.stdin.isTTY) throw new Error('首次启动请在 PowerShell 交互窗口选择项目，或用 -ProjectRoot 指定目录。');
    const choices = await discoverProjects(home, roots ?? []);
    const selected = new Set((roots ?? []).map(key));
    const terminal = createInterface({ input: process.stdin, output: process.stdout });
    try {
      while (true) {
        console.log('选择要共享的项目。输入编号切换勾选，多个编号用逗号隔开。直接回车保存。');
        if (!choices.length) console.log('暂未发现项目，可以稍后用 -ProjectRoot 指定目录。');
        choices.forEach((root, index) => console.log(`  [${selected.has(key(root)) ? 'x' : ' '}] ${index + 1}. ${root}`));
        const answer = (await terminal.question('项目编号 > ')).trim();
        if (!answer) break;
        const indices = [...new Set(answer.split(/[,，\s]+/).map(Number))];
        if (indices.some((index) => !Number.isInteger(index) || index < 1 || index > choices.length)) {
          console.log('请输入列表里的编号。');
          continue;
        }
        for (const index of indices) {
          const id = key(choices[index - 1]);
          if (selected.has(id)) selected.delete(id);
          else selected.add(id);
        }
      }
    } finally {
      terminal.close();
      process.stdin.pause();
    }
    roots = choices.filter((root) => selected.has(key(root)));
  }
  if (explicit || choose || !remembered) {
    await mkdir(state, { recursive: true });
    const temp = `${file}.${process.pid}.tmp`;
    try {
      await writeFile(temp, JSON.stringify({ roots }), { mode: 0o600 });
      await rename(temp, file);
    } finally { await rm(temp, { force: true }); }
  }
  return (await canonical(roots ?? [])).sort((a, b) => b.length - a.length);
}
