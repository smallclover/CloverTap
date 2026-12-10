function smooth(low, high, value) {
  const t = Math.max(0, Math.min(1, (value - low) / (high - low)));
  return t * t * (3 - 2 * t);
}

// A tilt, a smaller return swing and a soft stop, with zero velocity at rest.
function swing(progress, lag = 0) {
  if (progress <= 0 || progress >= 1) return 0;
  progress -= lag * 4 * progress * (1 - progress);
  return Math.sin(2 * Math.PI * progress) * Math.sin(Math.PI * progress) ** 2
      * (1.5 - progress);
}

// A compact cubic filter restores detail at fractional positions. Clamp it to
// the centre four samples so dark ink and alpha cannot ring across the outline.
function cubic(p0, p1, p2, p3, t) {
  return p1 + .5 * t * (p2 - p0 +
      t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)));
}

function limitedCubic(p0, p1, p2, p3, t) {
  return Math.max(Math.min(p1, p2), Math.min(Math.max(p1, p2), cubic(p0, p1, p2, p3, t)));
}

function premultiplied(image, index, channel) {
  return channel === 3 ? image[index+3] : image[index+channel] * image[index+3];
}

function row(image, x0, x1, x2, x3, offset, channel, fraction) {
  return limitedCubic(
      premultiplied(image, offset+x0, channel), premultiplied(image, offset+x1, channel),
      premultiplied(image, offset+x2, channel), premultiplied(image, offset+x3, channel),
      fraction);
}

function channelAt(image, channel, fx, fy, x0, x1, x2, x3, y0, y1, y2, y3) {
  return limitedCubic(
      row(image, x0, x1, x2, x3, y0, channel, fx),
      row(image, x0, x1, x2, x3, y1, channel, fx),
      row(image, x0, x1, x2, x3, y2, channel, fx),
      row(image, x0, x1, x2, x3, y3, channel, fx), fy);
}

// Filter in premultiplied colour so thin pastel hair stays clean against alpha.
function sample(image, result, out, x, y, width, height) {
  x = Math.max(0, Math.min(width - 1, x));
  y = Math.max(0, Math.min(height - 1, y));
  const left = Math.floor(x), top = Math.floor(y);
  const fx = x - left, fy = y - top;
  const x0 = Math.max(0, left-1) * 4, x1 = left * 4;
  const x2 = Math.min(width-1, left+1) * 4, x3 = Math.min(width-1, left+2) * 4;
  const stride = width * 4;
  const y0 = Math.max(0, top-1) * stride, y1 = top * stride;
  const y2 = Math.min(height-1, top+1) * stride, y3 = Math.min(height-1, top+2) * stride;
  const alpha = channelAt(image, 3, fx, fy, x0, x1, x2, x3, y0, y1, y2, y3);
  result[out+3] = Math.round(alpha);
  for (let channel = 0; channel < 3; channel++) {
    result[out+channel] = alpha < .5 ? 0 : Math.min(255, Math.round(
        channelAt(image, channel, fx, fy, x0, x1, x2, x3, y0, y1, y2, y3) / alpha));
  }
}

const motionFrames = 57;
const motionFrameMs = 50;

function* riffChunks(webp) {
  for (let offset = 12; offset + 8 <= webp.length;) {
    const size = webp.readUInt32LE(offset + 4);
    const end = offset + 8 + size + (size % 2);
    yield {tag: webp.toString('ascii', offset, offset + 4), offset, end};
    offset = end;
  }
}

async function matchFinalFrame(sharp, webp, width, height) {
  // RIFF ANMF chunks can use partial rectangles for the intermediate frames.
  // Save the decoded opening canvas to restore its exact neutral pose at the end.
  // https://developers.google.com/speed/webp/docs/riff_container#animation
  const animations = [...riffChunks(webp)].filter(chunk => chunk.tag === 'ANMF');
  if (animations.length < 2) throw new Error('Expected multiple WebP motion frames');
  const last = animations.at(-1);
  const neutral = await sharp(webp).webp({lossless:true}).toBuffer();
  const image = [...riffChunks(neutral)].find(chunk => chunk.tag === 'VP8L');
  if (!image) throw new Error('Expected a lossless WebP neutral pose');
  const pixels = neutral.subarray(image.offset, image.end);
  const widthOffset = 14, heightOffset = 17;
  const durationOffset = 20, flagsOffset = 23;
  const final = Buffer.alloc(24);
  final.write('ANMF');
  final.writeUInt32LE(16 + pixels.length, 4);
  final.writeUIntLE(width - 1, widthOffset, 3);
  final.writeUIntLE(height - 1, heightOffset, 3);
  final.writeUIntLE(motionFrameMs, durationOffset, 3);
  final[flagsOffset] = 2; // Replace the entire canvas, including transparent pixels.
  const lastDuration = webp.readUIntLE(last.offset + durationOffset, 3);
  const keepLast = lastDuration > motionFrameMs;
  if (keepLast) webp.writeUIntLE(lastDuration - motionFrameMs, last.offset + durationOffset, 3);
  const result = Buffer.concat([
    webp.subarray(0, keepLast ? last.end : last.offset), final, pixels, webp.subarray(last.end),
  ]);
  result.writeUInt32LE(result.length - 8, 4);
  return result;
}

async function encodeMotion(sharp, frames, width, height) {
  const webp = await sharp(Buffer.concat(frames), {
    raw: {width, height: height * frames.length, channels: 4, pageHeight: height},
  }).webp({
    loop: 1, delay: Array(frames.length).fill(motionFrameMs), quality: 80,
    alphaQuality: 100, smartSubsample: true, minSize: true, effort: 4,
  }).toBuffer();
  return matchFinalFrame(sharp, webp, width, height);
}

module.exports = {smooth, swing, sample, motionFrames, encodeMotion};
