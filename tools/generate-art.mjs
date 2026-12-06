import { mkdir, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(new URL('../server/package.json', import.meta.url));
const sharp = require('sharp');
// Export the legacy neutral illustrations into a separate output directory.
const root = fileURLToPath(new URL('../dist/legacy-demo-art/', import.meta.url));

const families = [
  ['gpt', 'GPT', '#347661'], ['claude', 'Claude', '#ad603d'],
  ['grok', 'Grok', '#53566c'], ['gemini', 'Gemini', '#4f65aa'],
  ['deepseek', 'DeepSeek', '#38638a'], ['glm', 'GLM', '#8454a8'],
  ['kimi', 'Kimi', '#46688e'], ['qwen', 'Qwen', '#7156a5'],
  ['minimax', 'MiniMax', '#a35064'], ['mistral', 'Mistral', '#a45b2b'],
  ['llama', 'Llama', '#417e9a'], ['hunyuan', '混元', '#43736f'],
  ['mimo', 'MiMo', '#916724'], ['seed', 'Seed', '#587344'],
  ['doubao', '豆包', '#a45177'],
];

const assets = ['mobile/assets', 'desktop/flutter/assets'];
const artUsage = '随应用提供的中性图示';
const models = families.map(([id, name]) => ({
  id, name,
  profile: '供三叶窗的模型分类使用。',
  trivia: '会话中的模型名称由本机工具报告。',
  description: '终端图示',
  format: 'standing',
  author: 'CloverTap',
  usage: artUsage,
  asset: `terminal-${id}.png`,
  toolPortraitAsset: `terminal-${id}.png`,
  assetWidth: 192,
  assetHeight: 192,
}));

function illustration(color) {
  return `
    <rect x="14" y="27" width="164" height="120" rx="18" fill="${color}"/>
    <rect x="25" y="38" width="142" height="98" rx="10" fill="#132329"/>
    <path d="M54 70l22 17-22 17m43 1h34" stroke="#e2ffef" stroke-width="8"
      fill="none" stroke-linecap="round" stroke-linejoin="round"/>
    <path d="M74 147h44v12h22a6 6 0 0 1 0 12H52a6 6 0 0 1 0-12h22z" fill="${color}"/>
  `;
}

function appMark(dark) {
  const fill = dark ? '#95dfa5' : '#255d44';
  return `<g fill="${fill}">
    <rect x="49" y="49" width="43" height="43" rx="5"/>
    <rect x="100" y="49" width="43" height="43" rx="5"/>
    <rect x="49" y="100" width="43" height="43" rx="5"/>
    <circle cx="121.5" cy="121.5" r="12"/>
  </g>`;
}

async function png(mark, size = 192, background = '') {
  const paper = background ? `<rect width="192" height="192" fill="${background}"/>` : '';
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}"
     viewBox="0 0 192 192">${paper}${mark}</svg>`;
  return sharp(Buffer.from(svg)).png().toBuffer();
}

async function write(relativePath, bytes) {
  const path = resolve(root, relativePath);
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, bytes);
}

async function writeAsset(path, bytes) {
  for (const destination of assets) await write(`${destination}/${path}`, bytes);
}

for (const [id, , color] of [...families, ['opencode', '', '#4b6671'], ['default', '', '#47605f']]) {
  await writeAsset(`models/terminal-${id}.png`, await png(illustration(color)));
}
await writeAsset('models/model-art.json', JSON.stringify({ models }, null, 2) + '\n');

for (const [tool, color] of [
  ['codex', '#347661'], ['claude-code', '#ad603d'],
  ['deepseek-harness', '#38638a'], ['opencode', '#4b6671'],
]) {
  await writeAsset(`tools/${tool}.png`, await png(illustration(color), 64));
}

const res = 'mobile/android/app/src/main/res';
for (const dark of [false, true]) {
  const suffix = dark ? '_black' : '';
  const background = dark ? '#000000' : '#ffffff';
  const mark = appMark(dark);
  await write(`shared/clovertap_about/assets/icons/${dark ? 'black' : 'white'}.png`,
    await png(mark, 192, background));
  await write(`${res}/drawable-xxxhdpi/clovertap_launcher_foreground${suffix}.png`,
    await png(mark, 432));
  for (const [density, size] of [['mdpi', 48], ['hdpi', 72], ['xhdpi', 96],
    ['xxhdpi', 144], ['xxxhdpi', 192]]) {
    await write(`${res}/mipmap-${density}/ic_launcher${suffix}.png`, await png(mark, size, background));
  }
  const image = await png(mark, 256, background);
  const header = Buffer.alloc(22);
  header.writeUInt16LE(1, 2);  // ICO type
  header.writeUInt16LE(1, 4);  // One 256 × 256 image (zero size bytes)
  header.writeUInt16LE(1, 10); // Color planes
  header.writeUInt16LE(32, 12);
  header.writeUInt32LE(image.length, 14);
  header.writeUInt32LE(header.length, 18);
  await write(`desktop/flutter/windows/runner/resources/app_icon${suffix}.ico`,
    Buffer.concat([header, image]));
}
