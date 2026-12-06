function smooth(low, high, value) {
  const t = Math.max(0, Math.min(1, (value - low) / (high - low)));
  return t * t * (3 - 2 * t);
}

// A tilt, a smaller return swing and a soft stop, with zero velocity at rest.
function swing(progress) {
  if (progress <= 0 || progress >= 1) return 0;
  return Math.sin(2 * Math.PI * progress) * Math.sin(Math.PI * progress) ** 2
      * (1.5 - progress);
}

// Sample in premultiplied colour so fine white hair keeps a clean transparent edge.
function sample(image, result, out, x, y, width, height) {
  x = Math.max(0, Math.min(width - 1, x));
  y = Math.max(0, Math.min(height - 1, y));
  const left = Math.floor(x), top = Math.floor(y);
  const fx = x - left, fy = y - top;
  const a = (top * width + left) * 4;
  const b = left + 1 < width ? a + 4 : a;
  const nextRow = top + 1 < height ? width * 4 : 0;
  const c = a + nextRow, d = b + nextRow;
  const wa = (1-fx) * (1-fy) * image[a+3], wb = fx * (1-fy) * image[b+3];
  const wc = (1-fx) * fy * image[c+3], wd = fx * fy * image[d+3];
  const alpha = wa + wb + wc + wd;
  result[out+3] = Math.round(alpha);
  if (alpha < 0.5) return;
  for (let channel = 0; channel < 3; channel++) {
    result[out+channel] = Math.round((wa * image[a+channel] + wb * image[b+channel]
        + wc * image[c+channel] + wd * image[d+channel]) / alpha);
  }
}

module.exports = {smooth, swing, sample};
