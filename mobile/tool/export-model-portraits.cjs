// Run from the checkout with the sharp dependency installed in server/.
const path = require('node:path');
const {createRequire} = require('node:module');
const sharp = createRequire(path.resolve(__dirname, '../../server/package.json'))('sharp');
const assets = path.resolve(__dirname, '../assets/models');
const catalog = require(path.join(assets, 'model-art.json'));
// Paper pockets between locks of hair, ornaments, or arms. The coordinates
// are in the resized crop, before the transparent top margin is added.
const backgroundSpaces = {
  // Pockets checked against the existing DeepSeek cutout, in source pixels.
  deepseek: [[322,554], [831,586], [290,497], [774,406], [824,483],
    [967,487], [233,614], [397,434], [340,468], [239,547], [370,459],
    [770,434], [407,316], [218,545], [336,690], [271,599]],
  grok: [[142,402], [722,558], [338,614], [715,502], [754,586], [608,567], [631,616]],
  glm: [[315,262], [329,309], [667,463], [691,553], [323,413]],
  minimax: [[274,313], [240,360], [258,378], [527,384], [233,356]],
  mistral: [[125,451], [179,433], [575,480], [494,312], [236,345], [568,461], [167,433]],
  llama: [[615,380], [656,472], [581,364], [637,440], [251,257]],
  hunyuan: [[160,536], [219,425], [238,268], [577,370], [617,447]],
  seed: [[364,321], [475,329], [518,342], [615,292], [658,366], [665,437], [568,400], [522,107], [279,176]],
  mimo: [], // The source already includes an alpha channel.
};

// Remove near-white paper connected to an edge or a checked background space.
async function removePaper(rgba, width, height, minPaper, backgroundSeeds) {
  const mask = new Uint8Array(width * height);
  const queue = new Int32Array(mask.length);
  let read = 0;
  let write = 0;
  function visit(pixel) {
    if (mask[pixel]) return;
    const index = pixel * 4;
    const r = rgba[index], g = rgba[index + 1], b = rgba[index + 2];
    const darkest = Math.min(r, g, b);
    if (darkest < minPaper || Math.max(r, g, b) - darkest > 13) return;
    mask[pixel] = 255;
    queue[write++] = pixel;
  }
  for (let x = 0; x < width; x++) {
    visit(x);
    visit((height - 1) * width + x);
  }
  for (let y = 0; y < height; y++) {
    visit(y * width);
    visit(y * width + width - 1);
  }
  for (const [x, y] of backgroundSeeds) visit(y * width + x);
  while (read < write) {
    const p = queue[read++];
    if (p % width > 0) visit(p - 1);
    if (p % width < width - 1) visit(p + 1);
    if (p >= width) visit(p - width);
    if (p < (height - 1) * width) visit(p + width);
  }
  const feathered = await sharp(Buffer.from(mask), {raw: {width, height, channels: 1}})
    .blur(0.55).greyscale().raw().toBuffer();
  for (let p = 0; p < mask.length; p++) {
    const alpha = 255 - feathered[p];
    const index = p * 4;
    rgba[index + 3] = alpha;
    if (alpha === 255) continue;
    for (let c = 0; c < 3; c++) {
      const color = alpha ? (rgba[index + c] - (255 - alpha)) * 255 / alpha : 0;
      rgba[index + c] = Math.max(0, Math.min(255, Math.round(color)));
    }
  }
}

async function exportPortrait(model) {
  const image = sharp(path.join(assets, model.asset));
  const source = await image.metadata();
  const [x, y, w, h] = model.toolPortraitCrop;
  const sx = source.width / model.originalWidth;
  const sy = source.height / model.originalHeight;
  const crop = {
    left: Math.round(x * sx),
    top: Math.round(y * sy),
    width: Math.round(w * sx),
    height: Math.round(h * sy),
  };
  const deepseek = model.id === 'deepseek';
  const {data, info: {width, height}} = await image.extract(crop)
    .resize({width: deepseek ? crop.width : 820, withoutEnlargement: true}).ensureAlpha().raw()
    .toBuffer({resolveWithObject: true});
  if (!source.hasAlpha) {
    const threshold = deepseek ? 244 : model.id === 'llama' ? 248 : 239;
    await removePaper(data, width, height, threshold, backgroundSpaces[model.id]);
  }
  const portrait = sharp(data, {raw: {width, height, channels: 4}});
  if (deepseek) {
    await portrait.png().toFile(path.join(assets, model.toolPortraitAsset));
    console.log(model.id, width, height);
  } else {
    await portrait
      .extend({top: 24, bottom: 0, left: 0, right: 0, background: {r: 0, g: 0, b: 0, alpha: 0}})
      .webp({quality: 92, alphaQuality: 100, effort: 6})
      .toFile(path.join(assets, model.toolPortraitAsset));
    console.log(model.id, width, height + 24);
  }
}

async function main() {
  const names = process.argv.slice(2);
  const eligible = catalog.models.filter(item => Object.hasOwn(backgroundSpaces, item.id));
  if (names.some(name => !Object.hasOwn(backgroundSpaces, name))) {
    throw new Error('Unrecognized portrait ID');
  }
  for (const model of eligible.filter(item => !names.length || names.includes(item.id))) {
    await exportPortrait(model);
  }
}
main().catch(error => {console.error(error); process.exitCode = 1;});
