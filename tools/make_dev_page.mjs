// Makes dev/index.html, the page round the dev build (sclondon.github.io/PenguinSlide/dev/).
//
//     godot --headless --export-pack "Dev" dev/dev.pck && node tools/make_dev_page.mjs
//
// Decision (2026-12-01, Claude's pick):
// - It uses the live game's engine files (build/) instead of another 39 MB copy. It checks
//   each one's SHA-256 and gives the engine those exact bytes. If any has changed, it shows
//   a message instead of running a mix. Then export the dev pack again with the Godot that
//   made build/ and run this again. The other way, a copy of its own, would add 39 MB.
// - It saves in a browser database of its own. Godot's web build names each database after
//   the folder it saves (IDBFS), so the live game's is "/userfs" and this one's is
//   "/userfs/godot". It never opens the live one, even with both pages open.
import { createHash } from 'node:crypto';
import fs from 'node:fs';

const root = new URL('../', import.meta.url);
const read = f => fs.readFileSync(new URL(f, root));
const sha = data => createHash('sha256').update(data).digest('hex');
const names = ['index.js', 'index.wasm', 'index.audio.worklet.js', 'index.audio.position.worklet.js'];
const engine = Object.fromEntries(names.map(n => [n, sha(read('build/' + n))]));
const pack = read('dev/dev.pck');
const version = sha(pack).slice(0, 10);
const config = {
  args: [], canvasResizePolicy: 2, emscriptenPoolSize: 8, ensureCrossOriginIsolationHeaders: true, executable: '../build/index',
  experimentalVK: false, focusCanvas: true, gdextensionLibs: [], godotPoolSize: 4,
  mainPack: 'dev.pck', persistentPaths: ['/userfs/godot'],
  fileSizes: { 'dev.pck': pack.length, '../build/index.wasm': read('build/index.wasm').length },
};
const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, user-scalable=no, initial-scale=1.0">
<meta name="robots" content="noindex">
<title>Fish &amp; Slips dev track</title>
<style>
html, body, #canvas { margin: 0; padding: 0; border: 0; }
body { color: #fff; background: #12364d; overflow: hidden; touch-action: none; font: 18px sans-serif; }
#canvas { display: block; }
#canvas:focus { outline: none; }
#status { position: absolute; inset: 0; background: #12364d; display: flex; flex-direction: column; justify-content: center; align-items: center; gap: 16px; padding: 24px; text-align: center; }
#status progress { width: 60%; }
</style>
</head>
<body>
<canvas id="canvas"></canvas>
<div id="status"><div id="words">Loading the dev track</div><progress id="bar"></progress></div>
<script>
const ENGINE = ${JSON.stringify(engine)};
const PACK = ${JSON.stringify('dev.pck?v=' + version)};
const CONFIG = ${JSON.stringify(config)};
const words = document.getElementById('words'), bar = document.getElementById('bar');
function stop(message) {
  words.textContent = message;
  bar.remove();
}
async function checked(name) {
  // revalidated, so an old copy a phone kept can't be mixed with a new one
  const got = await plainFetch('../build/' + name, { cache: 'no-cache' });
  if (!got.ok) throw new Error('Could not load ' + name + '. Check the connection and reload the page.');
  const bytes = await got.arrayBuffer();
  const hash = [...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))].map(b => b.toString(16).padStart(2, '0')).join('');
  if (hash !== ENGINE[name]) throw new Error("The game's engine has been updated since this page was made, so this page needs updating too. Nothing is wrong with the game itself.");
  return bytes;
}
const plainFetch = window.fetch.bind(window);
(async () => {
  if (!window.crypto || !crypto.subtle) throw new Error('This page needs a secure address (https).');
  const files = {};
  for (const name of Object.keys(ENGINE)) files[name] = await checked(name);
  // the engine asks for its files by name: give it the checked ones, and the newest game data
  window.fetch = (what, how) => {
    const url = new URL(typeof what === 'string' ? what : what.url, location.href);
    const here = url.pathname.split('/').pop();
    if (here === 'index.wasm' && files[here]) {
      const bytes = files[here];
      delete files[here];
      return Promise.resolve(new Response(bytes, { headers: { 'Content-Type': 'application/wasm', 'Content-Length': String(bytes.byteLength) } }));
    }
    return plainFetch(here === 'dev.pck' ? PACK : what, how);
  };
  // the sound worklets aren't fetched with fetch(), so they're swapped where they're added
  const add = window.AudioWorklet && AudioWorklet.prototype.addModule;
  if (add) AudioWorklet.prototype.addModule = function (url, options) {
    const name = String(url).split('/').pop().split('?')[0];
    const made = files[name] ? URL.createObjectURL(new Blob([files[name]], { type: 'text/javascript' })) : url;
    return add.call(this, made, options);
  };
  await new Promise((done, failed) => {
    const script = document.createElement('script');
    script.src = URL.createObjectURL(new Blob([files['index.js']], { type: 'text/javascript' }));
    script.onload = done;
    script.onerror = () => failed(new Error('The engine would not start. Reload the page.'));
    document.head.appendChild(script);
  });
  const missing = Engine.getMissingFeatures({ threads: false });
  if (missing.length) throw new Error('This browser is missing: ' + missing.join(', '));
  const engine = new Engine(CONFIG);
  await engine.startGame({ onProgress: (now, all) => { if (now > 0 && all > 0) { bar.value = now; bar.max = all; } } });
  document.getElementById('status').remove();
})().catch(err => { console.error(err); stop(err && err.message ? err.message : 'Something went wrong. Reload the page.'); });
</script>
</body>
</html>
`;
fs.writeFileSync(new URL('dev/index.html', root), html);
console.log(`dev page: pack ${(pack.length / 1e6).toFixed(2)} MB, address ends ?v=${version}`);
