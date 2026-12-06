// Run with no arguments to rebuild all new wallet idles, or pass portrait IDs.
const path = require('node:path');
const sharp = require(require.resolve('sharp', {paths: [path.resolve(__dirname, '../../../server')]}));
const poses = require('./poses.cjs');
const {smooth, swing, sample} = require('./sampling.cjs');
const assets = path.resolve(__dirname, '../../assets/models');
const catalog = require(path.join(assets, 'model-art.json')).models;

function eyeBounds(eyes, padding = 12) {
  const x = Math.floor(Math.min(...eyes.map(([cx,,rx]) => cx - rx)) - padding);
  const y = Math.floor(Math.min(...eyes.map(([,cy,,ry]) => cy - ry)) - padding);
  return {
    x, y,
    w: Math.ceil(Math.max(...eyes.map(([cx,,rx]) => cx + rx)) + padding) - x,
    h: Math.ceil(Math.max(...eyes.map(([,cy,,ry]) => cy + ry)) + padding) - y,
  };
}

function cursorCel(open, width, opacity) {
  const cel = Buffer.from(open);
  const scale = width / 400;
  for (let y = Math.floor(64 * scale); y < Math.ceil(75 * scale); y++) {
    for (let x = Math.floor(194 * scale); x < Math.ceil(209 * scale); x++) {
      const i = (y * width + x) * 4;
      const above = i - Math.round(9 * scale) * width * 4;
      for (let c = 0; c < 3; c++) {
        cel[i+c] = Math.round(open[above+c] * (1-opacity) + open[i+c] * opacity);
      }
    }
  }
  return cel;
}

async function eyeCels(id, open, width, height) {
  if (id === 'terminal') return [.5, 0].map(alpha => cursorCel(open, width, alpha));
  const bounds = eyeBounds(poses[id].eyes, id === 'doubao' ? 18 : 12);
  const scale = width / 400;
  const sheet = path.join(__dirname, 'eyes', id + '.webp');
  const meta = await sharp(sheet).metadata();
  const halfHeight = meta.height / 2;
  return Promise.all([0, 1].map(async row => {
    const patch = await sharp(sheet)
        .extract({left: 0, top: row * halfHeight, width: meta.width, height: halfHeight})
        .resize(Math.round(bounds.w * scale), Math.round(bounds.h * scale), {fit:'fill'})
        .png().toBuffer();
    return sharp(open, {raw:{width,height,channels:4}})
        .composite([{input:patch, left:Math.round(bounds.x*scale), top:Math.round(bounds.y*scale)}])
        .raw().toBuffer();
  }));
}

// Precompute the influence of the head and loose hair. Points outside these
// areas stay at their original coordinates, including handheld props and text.
function weights(spec, width, height) {
  const head = new Float32Array(width * height);
  const hair = new Float32Array(width * height);
  const scale = width / 400;
  const [cx, cy] = spec.pivot;
  for (let y = 0; y < height; y++) {
    const v = y / scale;
    const neck = 1 - smooth(cy - 12, cy + 30, v);
    for (let x = 0; x < width; x++) {
      const u = x / scale, index = y * width + x;
      // Preserve the outline where an opaque avatar or artwork meets the crop.
      const edge = smooth(0, 9, Math.min(u, 400-u, v, (height-1-y)/scale));
      head[index] = neck * edge * (1 - smooth(spec.headRadius * .72, spec.headRadius + 14, Math.abs(u-cx)));
      let drift = 0;
      for (const [lx, ly, rx, ry, amount] of spec.locks) {
        const distance = Math.hypot((u-lx)/rx, (v-ly)/ry);
        drift += (1 - smooth(.12, 1, distance)) * amount;
      }
      hair[index] = drift * scale * edge;
    }
  }
  return {head, hair};
}

function poseFrame(image, width, height, spec, influence, phase) {
  const output = Buffer.from(image);
  const angle = swing(phase / .92) * spec.tilt;
  const drift = swing((phase - .05) / .95) * Math.sign(spec.tilt);
  const px = spec.pivot[0] * width / 400, py = spec.pivot[1] * width / 400;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const k = y * width + x;
      if (influence.head[k] === 0 && influence.hair[k] === 0) continue;
      const theta = influence.head[k] * angle;
      const cosine = Math.cos(theta) - 1, sine = Math.sin(theta);
      const dx = x-px, dy = y-py;
      sample(image, output, k*4, x + cosine*dx + sine*dy - drift*influence.hair[k],
          y - sine*dx + cosine*dy, width, height);
    }
  }
  return output;
}

async function render(id) {
  const spec = poses[id];
  if (!spec) throw new Error('Unknown portrait: ' + id);
  const model = catalog.find(work => work.id === id);
  const filename = model?.toolPortraitAsset ?? model?.avatarAsset ??
      (id === 'opencode' ? 'opencode-tool-portrait.png' : 'default-robot.webp');
  const src = path.join(assets, filename);
  const meta = await sharp(src).metadata();
  const width = Math.min(meta.width, id === 'terminal' ? 256 : 480);
  const {data:open, info:{height}} = await sharp(src).resize({width}).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  const [half, closed] = await eyeCels(id, open, width, height);
  const influence = weights(spec, width, height);
  const frames = [open], delays = [650];
  const steps = 44;
  for (let frame = 1; frame < steps; frame++) {
    let eyes = open;
    if (frame === 15 || frame === 17) eyes = half;
    if (frame === 16) eyes = closed;
    if (id === 'terminal' && frame >= 16 && frame <= 20) eyes = closed;
    frames.push(poseFrame(eyes, width, height, spec, influence, frame/steps));
    delays.push(65);
  }
  frames.push(open);
  delays.push(2815);
  const dest = path.join(assets, id + '-tool-idle.webp');
  const info = await sharp(Buffer.concat(frames), {
    raw:{width, height:height * frames.length, channels:4, pageHeight:height},
  }).webp({loop:0,delay:delays,quality:82,alphaQuality:94,minSize:true,effort:5}).toFile(dest);
  console.log(id, width + 'x' + height, info.size);
}

if (require.main === module) {
  (async () => {
    const ids = process.argv.slice(2);
    for (const id of ids.length ? ids : Object.keys(poses)) await render(id);
  })().catch(error => { console.error(error); process.exitCode = 1; });
}
module.exports = {eyeBounds};
