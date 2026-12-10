import { readFile, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { parse as parseToml } from 'smol-toml';
import { parse as parseJsonc } from 'jsonc-parser';
import type { ParseError } from 'jsonc-parser';
import { reportedModel, resolvedModel } from './models.ts';
import type { ReportedModel } from './models.ts';

type Session = ReportedModel & { id: string; status: string; updatedAt: string };
type DefaultModel = ReportedModel & { changedAt: number };

// These files specify defaults for new sessions. Never expand environment or file
// references, and never include another field from a configuration file on the wire.
export async function configuredModel(id: string, home?: string): Promise<DefaultModel | undefined> {
  let value: unknown;
  let changedAt = 0;
  try {
    if (id === 'codex' && home) {
      const file = path.join(home, 'config.toml');
      const cfg = parseToml(await readFile(file, 'utf8')) as Record<string, any>;
      changedAt = (await stat(file)).mtimeMs;
      value = typeof cfg.profile === 'string' ? cfg.profiles?.[cfg.profile]?.model ?? cfg.model :
        cfg.models?.new_thread?.model ?? cfg.model;
    } else if (id === 'qoder' && home) {
      const cfg = JSON.parse(await readFile(path.join(home, '.models', 'default'), 'utf8'));
      value = cfg.key;
      changedAt = Number.isFinite(cfg.updatedAt) ? cfg.updatedAt : 0;
      if (changedAt && changedAt < 1e12) changedAt *= 1000;
    } else if (id === 'opencode') {
      const dir = path.join(process.env.XDG_CONFIG_HOME || path.join(homedir(), '.config'), 'opencode');
      const files = process.env.OPENCODE_CONFIG ? [process.env.OPENCODE_CONFIG] :
        ['opencode.jsonc', 'opencode.json'].map(name => path.join(dir, name));
      for (const file of files) {
        let raw: string;
        try { raw = await readFile(file, 'utf8'); }
        catch (err) { if ((err as NodeJS.ErrnoException).code === 'ENOENT') continue; throw err; }
        const errors: ParseError[] = [];
        value = parseJsonc(raw, errors, { allowTrailingComma: true })?.model;
        if (errors.length) return;
        if (value !== undefined) { changedAt = (await stat(file)).mtimeMs; break; }
      }
    }
  } catch { return; }
  if (typeof value === 'string' && /^[\w][\w.\-/:+]{0,179}$/.test(value)) {
    return { ...reportedModel(value), modelSource: 'selected', changedAt };
  }
}

export function toolModel(sessions: Session[], fallback?: DefaultModel) {
  // lastRunning is a historical observation. Only 'running' is a live signal.
  let active: Session | undefined;
  let recent: Session | undefined;
  const newer = (item: Session, prior?: Session) => !prior || item.updatedAt > prior.updatedAt ||
    item.updatedAt === prior.updatedAt && item.id < prior.id;
  for (const item of sessions) {
    if (item.status === 'running' && newer(item, active)) active = item;
    if (item.modelId && newer(item, recent)) recent = item;
  }
  const useDefault = !active && fallback && (!recent ||
    fallback.modelId !== recent.modelId && fallback.changedAt > Date.parse(recent.updatedAt));
  const evidence = useDefault ? fallback : active ?? recent;
  if (!evidence?.modelId) return;
  const { modelId, modelFamily, modelSource } = evidence;
  const { actualModelId, actualModelFamily } = resolvedModel(evidence.actualModelId);
  return { modelId, modelFamily, modelSource,
    ...(actualModelId ? { actualModelId, actualModelFamily } : {}),
    source: useDefault ? 'configured' : active ? 'active' : 'recent' };
}
