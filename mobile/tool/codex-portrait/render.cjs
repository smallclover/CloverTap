// Rebuild the Codex wallet cel from the bundled ZipZipPipe portrait and eye patches.
const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require(require.resolve('sharp', {paths: [path.resolve(__dirname, '../../../server')]}));
const assets = path.resolve(__dirname, '../../assets/models');
const source = path.join(assets, 'gpt-tool-portrait.png');
const target = path.join(assets, 'gpt-tool-idle.webp');
const width = 520, height = 411;
const {smooth, swing, sample, motionFrames, encodeMotion} = require('../portrait-idles/sampling.cjs');

async function cel(eye) {
  let image = sharp(source);
  if (eye) {
    const patch = {input: path.join(__dirname, eye + '.png'), left: 396, top: 367};
    image = sharp(await image.composite([patch]).png().toBuffer());
  }
  return image.resize(width, height).ensureAlpha().raw().toBuffer();
}

function pose(image, frame) {
  const progress = frame / (motionFrames - 1);
  const angle = swing(progress) * .040;
  const hairDrift = swing(progress, .043);
  const cosine = Math.cos(angle) - 1, sine = Math.sin(angle);
  const pixels = Buffer.from(image);
  for (let y = 0; y < height; y++) {
    const v = y / height;
    const head = 1 - smooth(.60, .92, v);
    const dy = y - height * .76;
    const loose = smooth(.43, .79, v) * (1 - smooth(.91, 1, v));
    for (let x = 0; x < width; x++) {
      const u = x / width, dx = x - width * .535;
      const sideHair = 1 - smooth(.31, .44, u) + smooth(.67, .80, u);
      const edge = smooth(0, .07, Math.min(u, (width - 1 - x) / width))
          * smooth(0, .024, v) * smooth(0, .11, (height - 1 - y) / height);
      if (!edge) continue;
      const drift = hairDrift * width * .014 * sideHair * loose;
      sample(image, pixels, (y*width+x)*4,
          x + edge * (head * (cosine*dx + sine*dy) - drift),
          y + edge * head * (cosine*dy - sine*dx), width, height);
    }
  }
  return pixels;
}

async function render() {
  const [open, half, shut] = await Promise.all([cel(), cel('half'), cel('shut')]);
  const frames = [open];
  for (let frame = 1; frame < motionFrames - 1; frame++) {
    let eyes = open;
    if (frame === 20 || frame === 22) eyes = half;
    if (frame === 21) eyes = shut;
    frames.push(pose(eyes, frame));
  }
  frames.push(open);
  await fs.writeFile(target, await encodeMotion(sharp, frames, width, height));
}
render().catch(error => { console.error(error); process.exitCode = 1; });
