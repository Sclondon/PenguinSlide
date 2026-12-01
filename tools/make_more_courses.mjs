// Writes tools/more_courses.json: a simple first pass of the last four stages, in the planner's
// format, for make_courses.mjs to add after the planner's own. (Layouts are Claude's picks.)
//
//     node tools/make_more_courses.mjs && node tools/make_courses.mjs
//
// Each is a list of pieces walked one after another from the lap line. Two plain straights
// ("A", heading back across, and "B", heading back down) are solved so that it closes, and the
// launch rises by however much the lap drops.
import fs from 'node:fs';
import { load, build, laps, rideLap } from '../art/courses/course_lib.mjs';

const RAD = Math.PI / 180, r4 = x => Math.round(x * 1e4) / 1e4, T = d => Math.tan(d * RAD);
const fwd = a => [Math.sin(a * RAD), -Math.cos(a * RAD)];
const GRAVITY = 19, LAND = 62, ALONG = 25, OVER = 4;
const shape = (profile, cross_deg = 0, side_height = 0, curve = 2) => ({ profile, profile_numbers: { start: { cross_deg: 0, side_height: 0, curve }, middle: { cross_deg, side_height, curve }, end: { cross_deg: 0, side_height: 0, curve } } });
const soft = { edge_left: { type: 'soft', width: 4 }, edge_right: { type: 'soft', width: 4 } }, rail = { edge_left: { type: 'rail' }, edge_right: { type: 'rail' } };
const FLAT = shape('flat');

// k: +1 turns right round the loop, -1 is its mirror image. Turns in `steps` are for +1.
function walk(spec, A, B) {
  const { k } = spec, G = T(spec.slope), W = T(13), joints = {}, pieces = [], lap = [], splits = [];
  let x = 0, y = 0, z = 0, h = 0, at = 'M', slope = T(12), hw = 12, n = 0;
  const put = id => { joints[id] = { pos: [r4(x), r4(y), r4(z)], heading: h, slope: r4(Math.atan(slope) / RAD), half_width: hw, progress: 0 }; return id; };
  const line = (length, turn, down, to, off = () => 0) => {
    const m = Math.max(3, Math.round(length / 7)), R = turn ? length / (turn * RAD) : 0, ease = Math.min(20, length / 2), mid = (down - (slope + to) * ease / 2) / (length - ease), from = slope;
    const fall = s => { const a = Math.min(s, ease), b = Math.max(0, Math.min(s, length - ease) - ease), e = Math.max(0, s - (length - ease)); return from * a + (mid - from) * a * a / (2 * ease) + mid * (b + e) + (to - mid) * e * e / (2 * ease); };
    const f = fwd(h), r = [-f[1], f[0]];
    return Array.from({ length: m + 1 }, (_, i) => {
      const t = i / m, q = fwd(h + turn * t), o = off(t), a = turn ? R * Math.sin(turn * t * RAD) : length * t, b = turn ? R * (1 - Math.cos(turn * t * RAD)) : 0;
      return [r4(x + f[0] * a + r[0] * b - q[1] * o), r4(y - fall(length * t)), r4(z + f[1] * a + r[1] * b + q[0] * o)];
    });
  };
  const go = (id, length, o = {}) => {
    const { turn = 0, to = G, down, wide = hw, ...more } = o, ease = Math.min(20, length / 2);
    const points = line(length, turn * k, down ?? (slope + to) * ease / 2 + G * (length - ease), to), next = `j${++n}`;
    pieces.push({ id, type: 'slide', from: { joint: at }, to: { joint: next }, surface: 'slide', half_width: hw === wide ? hw : [[0, hw], [1, wide]], bank: { gain: 0, max_deg: 0 }, checkpoints: [0.25, 0.75], ...FLAT, ...more, points });
    [x, y, z] = points.at(-1); h += turn * k; slope = to; hw = wide; lap.push(id); at = put(next);
  };
  const split = (id, length, ways) => {
    const from = at, half = hw / 2, S = slope, end = `${id}_R`;
    const made = ways.map((w, i) => {
      const { name, swing = 12, risk = 'safe', ...more } = w, sgn = i ? 1 : -1, name2 = `${id}_${name}`;
      pieces.push({ id: name2, type: 'slide', from: { joint: from, offset: sgn * half }, to: { joint: end, offset: sgn * half }, surface: 'slide', half_width: half, bank: { gain: 0, max_deg: 0 }, checkpoints: [0.4, 0.6], ...FLAT, ...more,
        points: line(length, 0, S * length, S, t => sgn * (half + swing * Math.sin(Math.PI * t) ** 2)) });
      return { id: name, pieces: [name2], risk };
    });
    const f = fwd(h); x = r4(x + f[0] * length); z = r4(z + f[1] * length); y = r4(y - S * length);
    put(end); splits.push({ id, from, to: end, ways: made }); lap.push({ split: id }); at = end;
  };
  const rowAt = (id, u) => ({ bubbles: [{ row: id, at: u, lats: [-6, -2, 2, 6], strong_lats: n > 2 ? [-6, 6] : [] }] });
  put('M');
  spec.steps({
    go, split, rowAt, G,
    turn: (id, deg, r, o = {}) => go(id, Math.abs(deg) * RAD * r, { turn: deg, ...shape('bank', 0, 3, 2.6), bank_side: deg * k > 0 ? 'left' : 'right', ...o }),
    waves: () => { go('to_waves', 30, { to: W, wide: 10 }); go('waves', 84, { to: W, down: W * 84, waves: { count: 4, height: 1.8, grow: 0, broad: 0.1 } }); go('run_out', 32, { ...rowAt('row_w', 0.8) }); },
    plainA: () => go('back', A), plainB: () => go('down', B),
    walk: surface => { go('to_walk', 34, { to: 0, wide: 9 }); go('on_foot', 22, { type: 'walk', surface, to: 0, down: 0 }); },
  });
  return { joints, pieces, lap, splits, x, y, z, h, at, G };
}

function finish(spec) {
  let A = 80, B = 80, d, time, along;
  for (let i = 0; i < 80; i++) {
    d = walk(spec, A, B);
    const rise = LAND * T(13) - d.y;
    time = Math.sqrt(2 * (rise + OVER) / GRAVITY) + Math.sqrt(2 * OVER / GRAVITY);
    along = ALONG * time;
    const ex = d.x * spec.k, ez = d.z - (LAND + along);
    if (Math.abs(ex) + Math.abs(ez) < 0.0005) break;
    A += ex; B -= ez;
  }
  if (A < 24 || B < 24) return { why: `its straights would be ${A.toFixed(0)} and ${B.toFixed(0)} m` };
  const { joints, pieces, lap, splits } = d, half = 10, drop = LAND * T(13);
  joints[d.at].pos = [0, r4(d.y), r4(LAND + along)]; joints[d.at].heading = 0;
  pieces.at(-1).points[pieces.at(-1).points.length - 1] = [...joints[d.at].pos];
  joints.J = { pos: [0, r4(drop), LAND], heading: 0, slope: 14, half_width: half, progress: 0 };
  pieces.push({ id: 'launch', type: 'launch', from: { joint: d.at }, to: { joint: 'J' }, launch: { how: spec.launch, time: r4(time) }, checkpoints: [0, 1] });
  pieces.push({ id: 'land', type: 'slide', from: { joint: 'J' }, to: { joint: 'M' }, surface: 'slide', half_width: [[0, half], [1, 12]], bank: { gain: 0, max_deg: 0 }, ...FLAT, ...soft, checkpoints: [0.25, 0.75],
    points: [0, 1, 2, 3, 4].map(i => [0, r4(drop * (1 - i / 4)), LAND * (1 - i / 4)]) });
  lap.push('launch', 'land');
  // the start, on the outside of the loop: a platform, and a quarter circle onto the landing's end
  const R = 34, side = -spec.k, slip = Array.from({ length: 9 }, (_, i) => { const a = (1 - i / 8) * Math.PI / 2, zz = R * Math.sin(a); return [r4(side * R * (1 - Math.cos(a))), r4(zz * T(13)), r4(zz)]; });
  const [sx, sy, sz] = slip[0], heading = -90 * side;
  joints.M.slope = 12; joints.D0 = { pos: slip[0], heading, slope: 1, half_width: 9 };
  joints.P1 = { pos: [sx, r4(sy + 1.6), sz], heading, slope: 0, half_width: 9 };
  joints.P0 = { pos: [r4(sx + 12 * side), r4(sy + 1.6), sz], heading, slope: 0, half_width: 9 };
  pieces.unshift({ id: 'platform', type: 'start', surface: spec.foot, from: { joint: 'P0' }, to: { joint: 'P1' }, half_width: 9, ...FLAT, once: true, checkpoints: [], points: [joints.P0.pos, [r4(sx + 6 * side), r4(sy + 1.6), sz], joints.P1.pos] },
    { id: 'drop_in', type: 'slide', surface: 'slide', from: { joint: 'D0' }, to: { joint: 'M' }, half_width: [[0, 9], [1, 12]], bank: { gain: 0, max_deg: 0 }, ...FLAT, once: true, checkpoints: [], points: slip });
  const course = { id: spec.id, name: spec.name, playable: true, laps: 3,
    surfaces: { [spec.foot]: { walk: true, friction: 0.8, brake: 0.35, foot_grip: 1, look: 'snow' }, [spec.rough]: { walk: false, friction: 0.45, brake: 0.35, foot_grip: 1, look: 'snow' } },
    joints, pieces, splits, lap, start: ['platform', 'drop_in'], lap_line: { joint: 'M' } };
  // each joint's share of a lap, by the planner's sums
  const c = build({ ...load(), courses: [structuredClone(course)] }, spec.id), sum = {}, seen = {};
  for (const l of laps(c)) { const run = rideLap(c, l.pieces, {}); if (!Number.isFinite(run.time)) return { why: `the sums get stuck: ${run.stuck}` }; for (const p of l.pieces) { sum[p] = (sum[p] || 0) + run.per[p].time; seen[p] = (seen[p] || 0) + 1; } }
  const mean = p => sum[p] / seen[p], at = {}; let t = 0;
  for (const s of lap) {
    if (typeof s === 'string') { at[c.byId[s].from.joint] = t; t += mean(s); continue; }
    const sp = splits.find(q => q.id === s.split); at[sp.from] = t;
    t += sp.ways.reduce((a, w) => a + w.pieces.reduce((b, p) => b + mean(p), 0), 0) / sp.ways.length;
  }
  for (const j in at) joints[j].progress = r4(at[j] / t);
  return { course, said: `${t.toFixed(0)} s a lap, straights ${A.toFixed(0)} and ${B.toFixed(0)} m, the launch rises ${(drop - d.y).toFixed(0)} m in ${time.toFixed(1)} s` };
}

const STAGES = [
  { id: 'underwater', name: 'Kelp Yourself', k: 1, slope: 10, foot: 'shells', rough: 'seabed', launch: 'bubble jet',
    // a kidney bean: a long round back, and a dent in its inside
    steps: ({ go, split, rowAt, turn, waves, plainA, plainB, walk }) => {
      go('current', 150, { ...shape('sheet', 0, 1.2), ...rowAt('row_1', 0.6) });
      turn('reef_turn', 60, 70);
      split('kelp', 110, [{ name: 'forest', patches: [{ from: 0.45, to: 0.55, surface: 'seabed' }] }, { name: 'channel', ...shape('trough', 0, 2.4, 2.6) }]);
      turn('round_turn', 120, 48);
      go('dent_1', 42, { turn: 40, ...shape('sheet', 0, 1) }); go('dent_2', 84, { turn: -80, ...shape('sheet', 0, 1) }); go('dent_3', 42, { turn: 40, ...shape('sheet', 0, 1) });
      waves(); plainB(); go('gather', 24, { wide: 12 });
      split('coral', 96, [{ name: 'arch', ...shape('trough', 0, 2, 2.6) }, { name: 'sand', ...soft }]);
      turn('low_turn', 90, 46); plainA(); turn('last_turn', 90, 46); walk('shells');
    } },
  { id: 'whale', name: 'Whale of a Time', k: -1, slope: 10.5, foot: 'tongue', rough: 'krill', launch: 'blowhole',
    // in at the mouth, along the ribs under a roof, and out down its back
    steps: ({ go, split, rowAt, turn, waves, plainA, plainB, walk }) => {
      go('mouth', 200, { ...rowAt('row_1', 0.6) });
      turn('throat', 90, 52);
      go('ribs', 110, { wide: 9, ...shape('tunnel_floor', 0, 3, 2.6), roof: [{ from: 0.15, to: 0.85, height: 10 }] });
      turn('tail_turn', 90, 52); go('gather_1', 24, { wide: 12 });
      split('back', 110, [{ name: 'spine', ...shape('ridge', 0, -0.6) }, { name: 'side', ...soft, patches: [{ from: 0.45, to: 0.52, surface: 'krill' }] }]);
      waves(); plainB(); go('gather_2', 24, { wide: 12 });
      split('fins', 96, [{ name: 'left', ...shape('trough', 0, 2.4, 2.6) }, { name: 'right' }]);
      turn('belly_turn', 90, 46); plainA(); turn('last_turn', 90, 46); walk('tongue');
    } },
  { id: 'pirate_ship', name: 'Walk the Plankton', k: 1, slope: 11, foot: 'planks', rough: 'nets', launch: 'spring plank',
    // short straight legs round a pointed bow
    steps: ({ go, split, rowAt, turn, waves, plainA, plainB, walk }) => {
      go('deck_1', 240, { ...rail, ...rowAt('row_1', 0.6) });
      turn('bow_1', 45, 50, { edge_left: { type: 'rail' } }); go('rail_1', 52, rail); turn('bow_2', 90, 42); go('rail_2', 52, rail); turn('bow_3', 45, 50);
      split('masts', 104, [{ name: 'port', ...rail }, { name: 'starboard', patches: [{ from: 0.45, to: 0.55, surface: 'nets' }] }]);
      go('zig', 38, { turn: 42 }); go('zag', 38, { turn: -42 });
      waves(); plainB(); go('gather', 24, { wide: 12 });
      split('hold', 90, [{ name: 'hatch', ...shape('trough', 0, 2, 2.6) }, { name: 'planks', ...rail }]);
      turn('stern_1', 90, 40); plainA(); turn('stern_2', 90, 40); walk('planks');
    } },
  { id: 'magic_castle', name: 'Castle Slipaway', k: -1, slope: 10.5, foot: 'carpet', rough: 'cushions', launch: 'springy cushion',
    // round rooms, one after another, round the outside of a courtyard
    steps: ({ go, split, rowAt, turn, waves, plainA, plainB, walk }) => {
      go('hall', 36, { ...shape('trough', 0, 1.5, 2.6), ...rowAt('row_1', 0.6) });
      turn('room_1a', -45, 46); turn('room_1b', 90, 46); turn('room_1c', -45, 46);
      turn('tower_1', 90, 48);
      split('stairs', 104, [{ name: 'rug', ...shape('sheet', 0, 1) }, { name: 'ramp', patches: [{ from: 0.45, to: 0.55, surface: 'cushions' }] }]);
      turn('tower_2', 90, 48);
      turn('room_2a', -40, 46); turn('room_2b', 80, 46); turn('room_2c', -40, 46);
      waves(); plainB(); go('gather', 24, { wide: 12 });
      split('gallery', 90, [{ name: 'left', ...shape('trough', 0, 2, 2.6) }, { name: 'right', ...soft }]);
      turn('tower_3', 90, 46); plainA(); turn('tower_4', 90, 46); walk('carpet');
    } },
];

const courses = [];
for (const spec of STAGES) {
  const got = finish(spec);
  console.log(`${spec.id}: ${got.course ? got.said : 'LEFT OUT, ' + got.why}`);
  if (got.course) courses.push(got.course);
}
fs.writeFileSync(new URL('./more_courses.json', import.meta.url), JSON.stringify({ courses }, null, 1) + '\n');
