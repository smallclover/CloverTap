// Rebuild the Codex wallet cel from the bundled ZipZipPipe portrait and eye patches.
const path = require('node:path');
const sharp = require(require.resolve('sharp', {paths: [path.resolve(__dirname, '../../../server')]}));
const assets = path.resolve(__dirname, '../../assets/models');
const source = path.join(assets, 'gpt-tool-portrait.png');
const target = path.join(assets, 'gpt-tool-idle.webp');
const width = 560, height = 443;
const frameMs = 60, movingFrames = 52;

const {smooth, swing, sample} = require('../portrait-idles/sampling.cjs');

async function cel(eye) {
  let image = sharp(source);
  if (eye) {
    const patch = {input: path.join(__dirname, eye + '.png'), left: 396, top: 367};
    image = sharp(await image.composite([patch]).png().toBuffer());
  }
  return image.resize(width, height).ensureAlpha().raw().toBuffer();
}

function pose(image, frame) {
  const progress = frame / movingFrames;
  const angle = swing(progress / .92) * .043;
  const hairDrift = swing((progress - .045) / .955);
  const pixels = Buffer.alloc(image.length);
  for (let y = 0; y < height; y++) {
    const v = y / height;
    const head = 1 - smooth(.63, .88, v);
    const theta = angle * head;
    const cosine = Math.cos(theta), sine = Math.sin(theta);
    const dy = y - height * .76;
    const loose = smooth(.43, .79, v) * (1 - smooth(.91, 1, v));
    for (let x = 0; x < width; x++) {
      const u = x / width, dx = x - width * .535;
      const sideHair = 1 - smooth(.31, .44, u) + smooth(.67, .80, u);
      const topLock = smooth(.42, .46, u) * (1 - smooth(.53, .56, u))
          * (1 - smooth(.15, .25, v));
      const drift = hairDrift * width * (.025 * sideHair * loose + .009 * topLock);
      sample(image, pixels, (y*width+x)*4,
          x + (cosine-1)*dx + sine*dy - drift,
          y - sine*dx + (cosine-1)*dy, width, height);
    }
  }
  return pixels;
}

async function render() {
  const [open, half, shut] = await Promise.all([cel(), cel('half'), cel('shut')]);
  const frames = [open], delays = [650];
  for (let frame = 1; frame < movingFrames; frame++) {
    let eyes = open;
    if (frame === 18 || frame === 20) eyes = half;
    if (frame === 19) eyes = shut;
    frames.push(pose(eyes, frame));
    delays.push(frameMs);
  }
  frames.push(open);
  delays.push(2550);
  await sharp(Buffer.concat(frames), {
    raw: {width, height: height * frames.length, channels: 4, pageHeight: height},
  }).webp({loop: 0, delay: delays, quality: 83, alphaQuality: 90, minSize: true, effort: 5})
      .toFile(target);
}
render().catch(error => { console.error(error); process.exitCode = 1; });
