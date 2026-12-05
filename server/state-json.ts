import { randomBytes } from 'node:crypto';
import { linkSync, renameSync, rmSync, writeFileSync } from 'node:fs';

export function writeStateJson(file: string, object: object, createOnly = false): boolean {
  const temporary = `${file}.${randomBytes(8).toString('hex')}.tmp`;
  try {
    writeFileSync(temporary, JSON.stringify(object), { flag: 'wx', mode: 0o600, flush: true });
    if (createOnly) linkSync(temporary, file);
    else renameSync(temporary, file);
    return true;
  } catch (error) {
    if (createOnly && (error as NodeJS.ErrnoException).code === 'EEXIST') return false;
    throw error;
  } finally {
    rmSync(temporary, { force: true });
  }
}
