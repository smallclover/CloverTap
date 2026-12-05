import { createHash } from 'node:crypto';
import { open, realpath } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import path from 'node:path';
import sharp from 'sharp';
import { within } from './projects.ts';

export type ImageSource = { local: string } | {
  file: string; offset: number; length: number; field: string; index: number; digest: string;
};
export type RowLocation = { file: string; offset: number; length: number };
const maxBytes = 24 * 1024 * 1024;
const maxPixels = 40_000_000;
const mime = new Map([['jpeg', 'image/jpeg'], ['png', 'image/png'], ['gif', 'image/gif'], ['webp', 'image/webp']]);
export const digest = (input: string) => createHash('sha256').update(input).digest('hex');
const clipboardName = /^codex-clipboard-[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\.(?:png|jpe?g|webp|gif)$/i;
let clipboardDirectories: Promise<string[]> | undefined;

export function isClipboardImage(file: string, directories: string[]): boolean {
  const parent = path.dirname(file);
  return clipboardName.test(path.basename(file)) && directories.some((directory) => path.relative(directory, parent) === '');
}

async function canReadLocalImage(root: string, file: string): Promise<boolean> {
  if (within(root, file)) return true;
  if (!clipboardName.test(path.basename(file))) return false;
  // Desktop Codex stores pasted images directly in the user's Windows temp folder.
  clipboardDirectories ??= Promise.all([
    tmpdir(), path.join(homedir(), 'AppData', 'Local', 'Temp'),
  ].map((directory) => realpath(directory).catch(() => ''))).then((paths) => paths.filter(Boolean));
  return isClipboardImage(file, await clipboardDirectories);
}

export function imageReference(part: any, location: RowLocation, field: string, index: number): ImageSource | undefined {
  if (typeof part?.path === 'string' && path.isAbsolute(part.path)) return { local: part.path };
  const url = typeof part === 'string' ? part : part?.image_url?.url ?? part?.image_url ?? part?.url;
  if (typeof url !== 'string' || !/^data:image\/(?:png|jpeg|jpg|gif|webp);base64,/i.test(url) ||
      url.length > Math.ceil(maxBytes * 4 / 3) + 64) return undefined;
  return { ...location, field, index, digest: digest(url) };
}

async function loadImage(source: ImageSource, root: string, excludedRoots: string[]): Promise<Buffer | undefined> {
  if ('local' in source) {
    const canonical = await realpath(source.local);
    if (excludedRoots.some((base) => within(base, canonical) || within(base, source.local)) ||
        !(await canReadLocalImage(root, canonical))) return undefined;
    const handle = await open(canonical, 'r');
    try {
      const stat = await handle.stat();
      if (!stat.isFile() || stat.size > maxBytes) return undefined;
      const result = Buffer.allocUnsafe(stat.size + 1);
      const { bytesRead } = await handle.read(result, 0, result.length, 0);
      return bytesRead === stat.size ? result.subarray(0, bytesRead) : undefined;
    } finally { await handle.close(); }
  }
  const handle = await open(source.file, 'r');
  try {
    const buffer = Buffer.allocUnsafe(source.length);
    const { bytesRead } = await handle.read(buffer, 0, buffer.length, source.offset);
    if (bytesRead !== buffer.length) return undefined;
    const { payload } = JSON.parse(buffer.toString('utf8'));
    const part = (source.field === 'item' ? payload?.item?.content : payload?.[source.field])?.[source.index];
    const value = typeof part === 'string' ? part : part?.image_url?.url ?? part?.image_url ?? part?.url;
    if (typeof value !== 'string' || digest(value) !== source.digest) return undefined;
    const data = Buffer.from(value.slice(value.indexOf(',') + 1), 'base64');
    return data.length > maxBytes ? undefined : data;
  } finally { await handle.close(); }
}

export async function renderImage(source: ImageSource, root: string, original: boolean, excludedRoots: string[] = []) {
  try {
    const buffer = await loadImage(source, root, excludedRoots);
    return buffer && await renderImageBuffer(buffer, original);
  } catch { return undefined; }
}

export async function renderImageBuffer(buffer: Buffer, original: boolean) {
  try {
    if (!buffer.length || buffer.length > maxBytes) return undefined;
    const image = sharp(buffer, { limitInputPixels: maxPixels });
    const meta = await image.metadata();
    const type = mime.get(meta.format ?? '');
    if (!type || !meta.width || !meta.height || meta.width * meta.height > maxPixels) return undefined;
    if (original) return { type, buffer };
    return { type: 'image/webp', buffer: await image.rotate().resize(384, 384, { fit: 'inside', withoutEnlargement: true }).webp({ quality: 76 }).toBuffer() };
  } catch { return undefined; }
}
