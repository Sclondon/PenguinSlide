// Turns the planner's art/courses/courses.json (then tools/more_courses.json, then the level editor's
// tools/courses/*.json, each replacing a course of the same id) into the one data file the game reads.
//
//     node tools/make_courses.mjs                      writes data/courses/courses.json
//     node tools/make_courses.mjs <plan.json> <out>    any other plan (the test course)
//     node tools/make_courses.mjs --serve              stays running for the level editor: each line
//         {"plan": <plan.json>, "out": <out>} on stdin is done as the line above, then "done" (or
//         "fail <why>") is printed; it quits when stdin closes
//
// Nothing is guessed: whatever a plan leaves out is listed under "missing" on its course, and
// whatever doesn't join up under "problems". Both are printed. (scripts/track/README.md)
import fs from 'node:fs';
import crypto from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { shape } from './course_shape.mjs';
import { jumps } from './course_jumps.mjs';
import { minimap } from './course_mini.mjs';
import { load, build, laps, rideLap, ride, arc, end, RAD, angle } from '../art/courses/course_lib.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const plans = load();
const serving = process.argv[2] === '--serve';
// the stages the planner hasn't laid out (tools/make_more_courses.mjs), unless it now has
if (!process.argv[2]) {
  const more = JSON.parse(fs.readFileSync(path.join(here, 'more_courses.json'), 'utf8')).courses;
  plans.courses.push(...more.filter(c => !plans.courses.some(p => p.id === c.id)));
  // courses saved by the level editor (level_editor/): each replaces the course of its id, or is added
  const edited = path.join(here, 'courses');
  if (fs.existsSync(edited)) for (const f of fs.readdirSync(edited).filter(f => f.endsWith('.json')).sort()) {
    for (const c of JSON.parse(fs.readFileSync(path.join(edited, f), 'utf8')).courses) {
      const at = plans.courses.findIndex(p => p.id === c.id);
      if (at >= 0) plans.courses[at] = c; else plans.courses.push(c);
    }
  }
}
let data = plans;
function use(extra) {
  data = extra ? { ...plans, ...extra } : plans;
  if (data.numbers_extra) data.numbers = { ...plans.numbers, ...data.numbers_extra };
}
use(process.argv[2] && !serving ? JSON.parse(fs.readFileSync(process.argv[2], 'utf8')) : null);
const out = process.argv[3] || path.join(here, '../data/courses/courses.json');
const TYPES = ['start', 'slide', 'walk', 'wave', 'launch'];
const r3 = x => Math.round(x * 1000) / 1000;
const r5 = x => Math.round(x * 100000) / 100000;

const widened = (p, q, side) => {
  const more = p.widen?.[side] || 0, len = p.length;
  if (!more) return 0;
  const k = Math.max(0, Math.min(1, Math.min(q.s, len - q.s) / Math.min(20, len / 2)));
  return more * k * k * (3 - 2 * k);
};

function convert(id) {
  const missing = [], problems = [];
  const lack = (where, what) => missing.push(`${where}: ${what}`);
  const bad = what => problems.push(what);
  const c = build(data, id), rounds = laps(c), start = c.start || [];

  // how long the planner's sums take over each piece, and the time at each of its samples
  const times = {}, lapTimes = [];
  for (const l of rounds) {
    // a lap still being laid out (in the level editor) may have no launch yet: ride it from its start
    const run = l.pieces.some(p => c.byId[p].type === 'launch') ? rideLap(c, l.pieces, {}) : ride(c, l.pieces, {});
    if (!Number.isFinite(run.time)) { bad(`the sums get stuck: ${run.stuck}`); continue; }
    lapTimes.push(run.time);
    for (const p of l.pieces) times[p] ||= run.per[p];
  }
  const begun = ride(c, start, {});
  for (const p of start) times[p] ||= begun.per[p];
  if (!lapTimes.length) bad('no lap time could be worked out');
  const lapTime = lapTimes.reduce((a, b) => a + b, 0) / Math.max(1, lapTimes.length);

  const joints = Object.keys(c.joints), jointAt = Object.fromEntries(joints.map((j, i) => [j, i]));
  const order = Object.fromEntries(c.pieces.map((p, i) => [p.id, i]));
  const onLap = new Set(rounds.flatMap(l => l.pieces));
  const splitOf = {};
  (c.splits || []).forEach((s, k) => s.ways.forEach((w, n) => w.pieces.forEach(p => { splitOf[p] = [k, n]; })));
  for (const p of c.pieces) if (!onLap.has(p.id) && !start.includes(p.id)) bad(`${p.id} isn't on the lap or the start`);

  // what can follow each piece, from the lap's own order and the start's
  const next = Object.fromEntries(c.pieces.map(p => [p.id, new Set()]));
  for (const l of rounds) l.pieces.forEach((p, i) => next[p].add(l.pieces[(i + 1) % l.pieces.length]));
  start.forEach((p, i) => next[p].add(i + 1 < start.length ? start[i + 1] : rounds[0].pieces[0]));
  const lapJoint = c.lap_line?.joint;
  if (!lapJoint) lack('course', 'lap_line.joint');
  else if (c.byId[rounds[0].pieces[0]].from.joint !== lapJoint) bad(`the lap line is at ${lapJoint}, but the lap starts at ${c.byId[rounds[0].pieces[0]].from.joint}`);
  for (const j of joints) if (c.joints[j].progress === undefined && c.pieces.some(p => onLap.has(p.id) && p.from.joint === j)) lack(`joint ${j}`, 'progress');
  if (!c.chick) lack('course', 'chick (the baby penguin)');
  if (!c.pieces.some(p => p.waves || p.type === 'wave')) lack('course', 'a wave section');
  if (c.playable === undefined) lack('course', 'playable (counts as false)');
  if (!c.laps) lack('course', 'laps (using 3)');

  const pieces = c.pieces.map(p => {
    if (!TYPES.includes(p.type)) bad(`${p.id}: unknown type "${p.type}"`);
    const lap = onLap.has(p.id), got = times[p.id], line = p.line, n = line.length;
    let clock = line.map((_, i) => i / (n - 1));
    if (got && got.time > 0) {
      clock = line.map((_, i) => Math.max(0, Math.min(1, (got.at[i] - got.t0) / got.time)));
      clock[0] = 0; clock[n - 1] = 1;
      for (let i = 1; i < n; i++) clock[i] = Math.max(clock[i], clock[i - 1]);
    } else bad(`${p.id}: no time, so its progress is spread evenly`);
    if (!p.checkpoints) lack(p.id, 'checkpoints');
    const o = {
      id: p.id, type: p.type, lap, next: [...next[p.id]].map(x => order[x]).sort((a, b) => a - b),
      from: jointAt[p.from.joint], to: jointAt[p.to.joint], from_offset: p.from.offset || 0, to_offset: p.to.offset || 0,
      split: splitOf[p.id]?.[0] ?? -1, way: splitOf[p.id]?.[1] ?? -1,
      progress: lap ? [c.joints[p.from.joint].progress ?? 0, p.to.joint === lapJoint ? 1 : c.joints[p.to.joint].progress ?? 0] : [],
      seconds: r3(got?.time || 0), clock: clock.map(r5),
      gates: (p.checkpoints || []).filter(x => x > 0 && x < 1),
    };
    if (p.type === 'launch') {
      const A = arc(c, p);
      if (!p.launch?.time) bad(`${p.id}: no launch.time`);
      if (!p.launch?.how) lack(p.id, 'launch.how');
      return { ...o, surface: '', length: r3(A.D), launch: { how: p.launch?.how || '', time: p.launch?.time || 0, up: r5(A.vy), along: r5(A.vh), heading: r5(A.heading * RAD), land_speed: r3(A.keep) } };
    }
    // ends exactly on the joints, so pieces can't miss each other by a few millimetres
    for (const [e, at] of [[p.from, line[0]], [p.to, line[n - 1]]]) {
      const want = end(c, e), off = Math.hypot(...want.pos.map((x, k) => x - at.pos[k]));
      if (off > 0.05) bad(`${p.id}: its line stops ${off.toFixed(2)} m from joint ${e.joint}`);
      at.pos = want.pos; at.heading = want.heading; at.slope = want.slope;
    }
    for (let i = 1; i < n; i++) line[i].heading = line[i - 1].heading + angle(line[i].heading - line[i - 1].heading);
    const steep = Math.max(...line.map(q => Math.abs(q.slope)));
    if (steep > 45) bad(`${p.id}: ${steep.toFixed(0)} degrees is too steep`);
    if (p.waves && p.pads?.length) bad(`${p.id}: boost pads on hills`);
    for (const b of p.bubbles || []) if (!b.set && !Array.isArray(b.lats)) lack(p.id, 'a row of bubbles has no lats');
    if (p.type === 'wave' && !p.waves) lack(p.id, 'waves (count, height, grow, broad)');
    if (p.waves && !(p.waves.count && p.waves.height)) lack(p.id, 'waves.count or waves.height');
    if (!p.surface) lack(p.id, 'surface');
    for (const s of [p.surface, ...(p.patches || []).map(q => q.surface)]) if (s && !c.S[s]) bad(`${p.id}: unknown surface "${s}"`);
    return { ...o, length: r3(p.length), surface: p.surface || 'slide',
      pos: line.flatMap(q => q.pos.map(r3)), heading: line.map(q => r5(q.heading * RAD)),
      grade: line.map(q => r5(-Math.tan(q.slope * RAD))), bend: line.map(q => r5(q.bend)),
      bank: line.map(q => (p.bank ? r5(Math.max(-p.bank.max_deg, Math.min(p.bank.max_deg, q.bend * p.bank.gain / RAD)) * RAD) : 0)),
      patches: p.patches || [], roof: p.roof || [], raised: !!p.raised, open_edge: p.open_edge || '',
      obstacles: p.obstacles || [],
      profile: p.profile || null, profile_numbers: p.profile_numbers || null, bank_side: p.bank_side || '', edge_left: p.edge_left || null, edge_right: p.edge_right || null,
      // widen: {left, right}, metres more (or less) on each side in the middle, back to the
      // table's width over 20 m at each end so the joints still meet (the level editor's)
      half_left: line.map(q => r3((q.hw_left ?? q.hw) + widened(p, q, 'left'))), half_right: line.map(q => r3((q.hw_right ?? q.hw) + widened(p, q, 'right'))),
      relief: p.relief || [], best_line: p.best_line || null,
      waves: p.waves || null, bubbles: p.bubbles || [], pads: p.pads || [], jumps: p.jumps || [],
      ...(p.set_piece ? { set_piece: p.set_piece } : {}), ...(p.set_place ? { set_place: p.set_place } : {}),
      ...(p.features?.length ? { features: p.features } : {}),
      ...(p.props?.length ? { props: p.props } : {}) };
  });

  const aprons = shape({ c, pieces, joints: c.joints, names: joints, lapJoint, lack, bad });

  jumps(pieces, lack);
  const mini = minimap(c, pieces, order);

  // where one start piece stands above the next, racers jump down
  const drops = [];
  for (let i = 0; i + 1 < start.length; i++) {
    const a = c.byId[start[i]], b = c.byId[start[i + 1]];
    if (a.to.joint === b.from.joint) continue;
    const A = end(c, a.to).pos, B = end(c, b.from).pos;
    if (Math.hypot(A[0] - B[0], A[2] - B[2]) > 0.05) bad(`${a.id} doesn't stand over the start of ${b.id}`);
    drops.push({ piece: order[a.id], next: order[b.id], height: r3(A[1] - B[1]) });
  }
  // the pieces at each joint have to cover its whole width
  for (const j of joints) for (const side of ['from', 'to']) {
    const meet = c.pieces.filter(p => p[side].joint === j && p.type !== 'launch');
    if (!meet.length) continue;
    const at = p => p.line[side === 'from' ? 0 : p.line.length - 1].hw, w = c.joints[j].half_width;
    const left = Math.min(...meet.map(p => (p[side].offset || 0) - at(p))), right = Math.max(...meet.map(p => (p[side].offset || 0) + at(p)));
    if (Math.abs(left + w) > 0.05 || Math.abs(right - w) > 0.05) bad(`joint ${j} is ${w} m each way, but its "${side}" pieces cover ${r3(left)} to ${r3(right)} m`);
  }

  const made = {
    id: c.id, name: c.name, ...(c.stage ? { stage: c.stage } : {}), ...(c.variety === false ? { variety: false } : {}), playable: c.playable === true, laps: c.laps || 3, lap_time: r3(lapTime), gravity: c.N.gravity, surfaces: c.S,
    joints: joints.map(j => ({ id: j, pos: c.joints[j].pos, heading: r5(c.joints[j].heading * RAD), grade: r5(-Math.tan(c.joints[j].slope * RAD)), half_width: c.joints[j].half_width, progress: c.joints[j].progress ?? 0 })),
    lap_joint: lapJoint ? jointAt[lapJoint] : 0, lap: rounds[0].pieces.map(p => order[p]), start: start.map(p => order[p]), drops,
    splits: (c.splits || []).map(s => ({ id: s.id, from: jointAt[s.from], to: jointAt[s.to], ways: s.ways.map(w => ({ id: w.id, risk: w.risk || '', pieces: w.pieces.map(p => order[p]) })) })),
    chick: c.chick || null, mini, sections: c.sections ? c.sections.map(s => ({ ...s, piece: order[s.piece] ?? bad(`section ${s.number}: no piece called ${s.piece}`) ?? 0 })) : [], aprons, pieces, missing, problems,
  };
  made.fingerprint = crypto.createHash('sha256').update(JSON.stringify(made)).digest('hex').slice(0, 12);
  return made;
}

function write(courses, out) {
  fs.mkdirSync(path.dirname(path.resolve(out)), { recursive: true });
  fs.writeFileSync(out, '{"courses":[\n' + courses.map(c => JSON.stringify(c)).join(',\n') + '\n]}\n');
}

if (serving) {
  const readline = await import('node:readline');
  const lines = readline.createInterface({ input: process.stdin });
  lines.on('line', line => {
    try {
      const ask = JSON.parse(line);
      use(JSON.parse(fs.readFileSync(ask.plan, 'utf8')));
      write(data.courses.map(c => convert(c.id)), ask.out);
      console.log('done');
    } catch (e) {
      console.log('fail ' + String(e && e.stack || e).replace(/\n/g, ' | '));
    }
  });
  lines.on('close', () => process.exit(0));
} else {
const courses = data.courses.map(c => convert(c.id));
write(courses, out);
for (const c of courses) {
  console.log(`${c.id}: ${c.pieces.length} pieces, ${c.laps} laps of ${c.lap_time.toFixed(1)} s, ${c.fingerprint}${c.playable ? '' : ' (not playable)'}`);
  for (const p of c.problems) console.log(`  PROBLEM  ${p}`);
  for (const m of c.missing) console.log(`  missing  ${m}`);
}
console.log(`${out}: ${(fs.statSync(out).size / 1024).toFixed(0)} KB`);
}
