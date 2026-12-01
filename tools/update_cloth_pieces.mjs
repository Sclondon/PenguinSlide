// Puts each kind's printed row (KINDROW ...) into scripts/cloth_pieces.gd's KINDS, after "first".
//   node tools/update_cloth_pieces.mjs <cloth_pieces.gd from the base> <out> <build log> [<build log> ...]
// "first" only gets its cape's right tips. It also lets a kind have pieces of its own ("extra").
import fs from 'fs';
const [, , base, out, ...logs] = process.argv;
let t = fs.readFileSync(base, 'utf8').replace(/\r\n/g, '\n');
const rows = logs.map(f => {
  const lines = fs.readFileSync(f, 'utf8').split(/\r?\n/).filter(l => l.startsWith('KINDROW ')).map(l => l.slice(8));
  if (!lines.length) throw new Error('no KINDROW in ' + f);
  return lines.join('\n');
});
const end = '},\n}}\n';
const at = t.indexOf(end);
if (at < 0 || t.indexOf(end, at + 1) >= 0) throw new Error('KINDS should end once with ' + JSON.stringify(end));
t = t.slice(0, at) + '},\n},\n' + rows.join('\n') + '\n}\n' + t.slice(at + end.length);
const one = (a, b) => { if (t.split(a).length !== 2) throw new Error('not once: ' + a); t = t.replace(a, () => b); };
one('\tvar table := TABLE.duplicate(true)\n', '\tvar table := TABLE.duplicate(true)\n\ttable.merge((kind.get("extra", {}) as Dictionary).duplicate(true))\n');
one('##   limits  anything in TABLE', '##   extra   pieces only this kind has, as in TABLE (the macaroni\'s crest)\n##   limits  anything in TABLE');
// our own cape's last bones, as build_penguin.py prints them (the base's table had older ones)
if (t.includes('"cape_l": 0.197, "cape_m": 0.2398, "cape_r": 0.197,'))
  one('"cape_l": 0.197, "cape_m": 0.2398, "cape_r": 0.197,', '"cape_l": 0.1932, "cape_m": 0.2313, "cape_r": 0.1932,');
fs.writeFileSync(out, t);
console.log('wrote', out, rows.length, 'kinds');
