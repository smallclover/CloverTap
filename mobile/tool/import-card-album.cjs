// Import the approved album's figure crops and engravings, and the 3 upstream cards.
// Usage: node tool/import-card-album.cjs <Chromium executable>
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const browser = process.argv[2];
if (!browser) throw new Error('Pass the path to a Chromium executable.');
const root = path.resolve(__dirname, '../..');
const reference = path.join(root, 'work/model-card-album');
const upstream = path.join(root, 'work/holo-originals-694a939');
const output = path.join(root, 'mobile/assets/card_album');
fs.mkdirSync(output, { recursive: true });
const approved = fs.readFileSync(path.join(reference, '模型娘收藏卡册-竖屏.html'), 'utf8');
const roles = JSON.parse(approved.match(/<script id="catalog" type="application\/json">(.*?)<\/script>/s)[1]);
if (roles.length !== 17 || roles.filter(role => role.special).length !== 3) {
  throw new Error('Unexpected card inventory in the approved album.');
}

// Run the exact canvas drawing code from the approved sample once. Package
// the resulting paper separately so the portrait and shine can move in Flutter.
const probe = fs.realpathSync(fs.mkdtempSync(path.join(reference, 'engraving-')));
if (path.dirname(probe) !== fs.realpathSync(reference)) {
  throw new Error('The rendering directory must be inside the album reference directory.');
}
try {
  const html = path.join(probe, 'engraving.html');
  const artwork = fs.readFileSync(path.join(reference, 'source/card-face.js'), 'utf8');
  const papers = roles.map(({ id, finish }) => ({ id, finish }));
  fs.writeFileSync(html, `<!doctype html><meta charset="utf-8"><pre></pre><script>
${artwork}
document.querySelector('pre').textContent = JSON.stringify(Object.fromEntries(
  ${JSON.stringify(papers)}.map(role => [role.id, engravedPaper(role).toDataURL('image/webp', .94)])));
</script>`);
  const dom = execFileSync(browser, ['--headless', '--disable-gpu', '--no-first-run',
    `--user-data-dir=${path.join(probe, 'profile')}`, '--dump-dom', pathToFileURL(html).href],
    { maxBuffer: 8 * 1024 * 1024, encoding: 'utf8', windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
  const engravings = JSON.parse(dom.match(/<pre>(.*?)<\/pre>/s)[1]);
  for (const { id, figure } of roles) {
    for (const [art, data] of [['paper', engravings[id]], ['figure', figure]]) {
      const prefix = 'data:image/webp;base64,';
      if (!data?.startsWith(prefix)) throw new Error(`Missing ${id} ${art}`);
      fs.writeFileSync(path.join(output, `${id}-${art}.webp`), Buffer.from(data.slice(prefix.length), 'base64'));
    }
  }
} finally {
  fs.rmSync(probe, { recursive: true, force: true });
}

const originals = JSON.parse(fs.readFileSync(path.join(upstream, 'cards.json'), 'utf8').replace(/^\uFEFF/, ''));
const specials = {};
for (const { id, special } of roles.filter(role => role.special)) {
  const card = originals.find(card => card.id === special.id);
  card.thumb = copyArt(card.thumb, `${id}-special.webp`);
  for (const [layer, source] of Object.entries(card.layers)) {
    card.layers[layer] = copyArt(source, `${id}-${layer}.webp`);
  }
  card.shader.glints = card.shader.glints.map(({ x, y, size, phase }) => [x, y, size, phase]);
  specials[id] = card;
}
fs.writeFileSync(path.join(output, 'specials.js'), `const specials = ${JSON.stringify(specials, null, 2)};\n`);
fs.copyFileSync(path.join(upstream, 'js/sar_webgl.js'), path.join(output, 'sar_webgl.js'));
fs.copyFileSync(path.join(upstream, 'LICENSE'), path.join(output, 'LICENSE.txt'));

function copyArt(from, to) {
  fs.copyFileSync(path.join(upstream, from), path.join(output, to));
  return to;
}
