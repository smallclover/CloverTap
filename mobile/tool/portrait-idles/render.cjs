// Run with no arguments to rebuild all new wallet idles, or pass portrait IDs.
const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require(require.resolve('sharp', {paths: [path.resolve(__dirname, '../../../server')]}));
const poses = require('./poses.cjs');
const {smooth, swing, sample, motionFrames, encodeMotion} = require('./sampling.cjs');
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
  for (let y = Math.floor(94 * scale); y < Math.ceil(106 * scale); y++) {
    for (let x = Math.floor(194 * scale); x < Math.ceil(212 * scale); x++) {
      const i = (y * width + x) * 4;
      const above = i + Math.round(12 * scale) * width * 4;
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
  const [left, right] = spec.rigidHead ?? [cx - spec.headRadius, cx + spec.headRadius];
  const [neckTop, neckBottom] = spec.neck ?? [cy - 28, cy + 52];
  const fade = spec.headFade ?? 62;
  for (let y = 0; y < height; y++) {
    const v = y / scale;
    const neck = 1 - smooth(neckTop, neckBottom, v);
    const verticalEdge = smooth(0, 16, v) * smooth(0, 38, (height-1-y)/scale);
    for (let x = 0; x < width; x++) {
      const u = x / scale, index = y * width + x;
      const edge = verticalEdge * smooth(0, 28, Math.min(u, (width-1-x)/scale));
      // Keep ears, horns and headwear inside the same rigid rotation as the face.
      const sides = smooth(left - fade, left, u) * (1 - smooth(right, right + fade, u));
      head[index] = neck * sides * edge;
      let drift = 0;
      for (const [lx, ly, rx, ry, amount] of spec.locks) {
        const distance = Math.hypot((u-lx)/rx, (v-ly)/ry) / 1.22;
        drift += (1 - smooth(0, 1, distance)) * amount;
      }
      hair[index] = drift * .6 * scale * edge;
    }
  }
  return {head, hair};
}

function poseFrame(image, width, height, spec, influence, phase) {
  const output = Buffer.from(image);
  const angle = swing(phase) * spec.tilt;
  const drift = swing(phase, .048) * Math.sign(spec.tilt);
  const cosine = Math.cos(angle) - 1, sine = Math.sin(angle);
  const px = spec.pivot[0] * width / 400, py = spec.pivot[1] * width / 400;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const k = y * width + x;
      if (influence.head[k] === 0 && influence.hair[k] === 0) continue;
      const head = influence.head[k], hair = influence.hair[k];
      const dx = x-px, dy = y-py;
      sample(image, output, k*4, x + head * (cosine*dx + sine*dy) - drift*hair,
          y + head * (cosine*dy - sine*dx), width, height);
    }
  }
  return output;
}

async function render(id) {
  const spec = poses[id];
  if (!spec) throw new Error('Unknown portrait: ' + id);
  const model = catalog.find(work => work.id === id);
  const filename = model?.toolPortraitAsset ?? model?.avatarAsset ??
      (id === 'opencode' ? 'opencode-tool-portrait.png' : 'terminal-device-portrait.webp');
  const src = path.join(assets, filename);
  const meta = await sharp(src).metadata();
  const width = Math.min(meta.width, 440);
  const {data:open, info:{height}} = await sharp(src).resize({width}).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  const [half, closed] = await eyeCels(id, open, width, height);
  const influence = weights(spec, width, height);
  const frames = [open];
  const steps = motionFrames - 1;
  for (let frame = 1; frame < steps; frame++) {
    let eyes = open;
    if (id === 'terminal') {
      if (frame === 19 || frame === 25) eyes = half;
      if (frame >= 20 && frame < 25) eyes = closed;
    } else {
      if (frame === 19 || frame === 21) eyes = half;
      if (frame === 20) eyes = closed;
    }
    frames.push(poseFrame(eyes, width, height, spec, influence, frame/steps));
  }
  frames.push(open);
  const dest = path.join(assets, id + '-tool-idle.webp');
  const webp = await encodeMotion(sharp, frames, width, height);
  await fs.writeFile(dest, webp);
  console.log(id, width + 'x' + height, webp.length);
}

if (require.main === module) {
  (async () => {
    const ids = process.argv.slice(2);
    for (const id of ids.length ? ids : Object.keys(poses)) await render(id);
  })().catch(error => { console.error(error); process.exitCode = 1; });
}
module.exports = {eyeBounds};
