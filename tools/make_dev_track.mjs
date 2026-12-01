// Writes tests/dev_track_plan.json: the tuning course, with every track feature in its
// own numbered section, in the planner's format. Never listed with the game's courses.
//
//     node tools/make_dev_track.mjs && node tools/make_courses.mjs tests/dev_track_plan.json data/courses/dev_track.json
//
// It's laid out by walking: each go() is one piece, so a section can be changed or added
// without working anything else out. What's left over is solved: the slope of the plain
// pieces (so the lap comes back to its own height) and two plain straights (its own place).
import fs from 'node:fs';
import { load, build, laps, rideLap, steady as settle } from '../art/courses/course_lib.mjs';

const RAD = Math.PI / 180, r2 = x => Math.round(x * 100) / 100, r4 = x => Math.round(x * 1e4) / 1e4;
const fwd = a => [Math.sin(a * RAD), -Math.cos(a * RAD)];
const deg = g => Math.atan(g) / RAD;
const numbers = (...at) => Object.fromEntries(at.map(([cross_deg, side_height, curve], i) => [['start', 'middle', 'end'][i], { cross_deg, side_height, curve }]));
const LEVEL = [0, 0, 2], flat = { profile: 'flat', profile_numbers: numbers(LEVEL, LEVEL, LEVEL) };
const shape = (profile, middle, more = {}) => ({ profile, profile_numbers: numbers([0, 0, middle[2]], middle, [0, 0, middle[2]]), ...more });
const soft = { type: 'soft', width: 4 }, wall = { type: 'wall' }, rail = { type: 'rail' }, drop = { type: 'drop' };
const STEEP = Math.tan(13 * RAD), FASTEST = Math.tan(20 * RAD); // about 22 and 35 m/s
const HUGE = { rise: 158, along: 180, time: 4.95 }, RISE = 80, HOP = 70, RISE_TIME = 3.65, LIFT = { rise: 150, along: 150, time: 4.85 };

// G: the slope of plain pieces (rise over run); A and B: the two plain straights
// How fast a tucked slide settles at on a slope (the planner's numbers)
const N = Object.fromEntries(Object.entries(load().numbers).map(([k, v]) => [k, v.value]));
const steady = s => Math.round(settle(N, deg(s)) * 10) / 10;
for (const [d, v] of [[3, 9.2], [6.9, 11.8], [12, 20.1]]) if (Math.abs(settle(N, d) - v) > 0.1) console.log(`PROBLEM  ${d} degrees should settle at ${v} m/s, not ${settle(N, d).toFixed(1)}`);
function make(G, A, B) {
  const joints = {}, pieces = [], lap = [], splits = [], sections = [];
  let x = 0, y = 0, z = 0, h = 0, at = 'M', g = G, slope = G, hw = 12, count = 0;
  const put = (id, s = slope, half = hw) => { joints[id] = { pos: [r4(x), r4(y), r4(z)], heading: h, slope: r4(deg(s)), half_width: half, progress: 0 }; return id; };
  const plain = () => { g = G; }, steep = () => { g = STEEP; };
  // the points of a straight or bend; its slope eases from one end's to the middle's to the other's
  function line(length, turn, down, from, to, off = () => 0) {
    const n = Math.max(3, Math.round(length / 7)), R = turn ? length / (turn * RAD) : 0, ease = Math.min(20, length / 2);
    const mid = (down - (from + to) * ease / 2) / (length - ease);
    const fall = s => {
      const a = Math.min(s, ease), b = Math.max(0, Math.min(s, length - ease) - ease), e = Math.max(0, s - (length - ease));
      return from * a + (mid - from) * a * a / (2 * ease) + mid * b + (e > 0 ? mid * e + (to - mid) * e * e / (2 * ease) : 0);
    };
    const f = fwd(h), r = [-f[1], f[0]];
    return Array.from({ length: n + 1 }, (_, i) => {
      const t = i / n, q = fwd(h + turn * t), o = off(t);
      const ahead = turn ? R * Math.sin(turn * t * RAD) : length * t, side = turn ? R * (1 - Math.cos(turn * t * RAD)) : 0;
      return [r4(x + f[0] * ahead + r[0] * side - q[1] * o), r4(y - fall(length * t)), r4(z + f[1] * ahead + r[1] * side + q[0] * o)];
    });
  }
  // one piece. down: metres lost (default: plain slope); to: the slope it leaves with
  function go(id, length, o = {}) {
    const { turn = 0, down, to = g, wide = hw, narrow, end, ...more } = o;
    const fall = down ?? (slope + to) / 2 * Math.min(20, length / 2) + g * (length - Math.min(20, length / 2));
    const points = line(length, turn, fall, slope, to), next = end || `j${++count}`;
    pieces.push({ id, type: 'slide', from: { joint: at }, to: { joint: next }, surface: 'slide', half_width: narrow ? [[0, hw], [0.25, narrow], [0.75, narrow], [1, wide]] : hw === wide ? hw : [[0, hw], [1, wide]],
      bank: { gain: 0, max_deg: 0 }, edge_left: wall, edge_right: wall, checkpoints: [0.25, 0.75], ...flat, ...more, points });
    [x, y, z] = points.at(-1); h += turn; slope = to; hw = wide; lap.push(id); at = put(next);
  }
  // a short level place to start a section from
  const pad = (number, name, speed, features, o = {}) => {
    const id = `pad_${number}`;
    go(id, 18, { to: 0, down: slope * 4.5, ...o });
    sections.push({ number, name, piece: id, at: 0.7, lat: 0, speed, steady: steady(g), features });
  };
  const launch = (id, along, rise, time, how, lands, land) => {
    const f = fwd(h); x = r4(x + f[0] * along); z = r4(z + f[1] * along); y = r4(y + rise);
    slope = Math.tan(14 * RAD); hw = land;
    pieces.push({ id, type: 'launch', from: { joint: at }, to: { joint: lands }, launch: { how, time }, checkpoints: [0, 1] });
    lap.push(id); at = put(lands);
  };
  // two ways side by side that swing apart and back (o: each way's own settings)
  function split(id, length, swing, extra, left, right, names) {
    const from = at, half = hw / 2, down = g * length, S = slope;
    const ways = [[-1, left], [1, right]].map(([sgn, o], k) => {
      const w = `${id}_${names[k]}`;
      pieces.push({ id: w, type: 'slide', from: { joint: from, offset: sgn * half }, to: { joint: `${id}_R`, offset: sgn * half }, surface: 'slide', half_width: half,
        bank: { gain: 0, max_deg: 0 }, edge_left: wall, edge_right: wall, checkpoints: [0.4, 0.6], ...flat, ...o,
        points: line(length, 0, down, S, S, t => sgn * (half + swing * Math.sin(Math.PI * t) ** 2)) });
      return { id: names[k], pieces: [w], risk: 'safe' };
    });
    const f = fwd(h); x = r4(x + f[0] * length); z = r4(z + f[1] * length); y = r4(y - down);
    put(`${id}_R`, S); splits.push({ id, from, to: `${id}_R`, ways, ...extra }); lap.push({ split: id }); at = `${id}_R`;
  }

  // ---- 1. start: the platform and slip road are added at the end
  put('M');
  go('run_up', 30);
  steep();
  // ---- 2. every cross-section, one straight after another, so their blends are there too
  pad(2, 'Cross-sections', 15, ['trough', 'wide slope', 'flat', 'ridge', 'left bank', 'sheet', 'tunnel floor', 'roof'], { to: 0 });
  go('trough', 75, shape('trough', [0, 3.2, 2.6], { wide: 8 }));
  go('slope', 75, { ...shape('slope', [4, 0, 2]), edge_left: soft, edge_right: soft, wide: 12, narrow: 15 });
  go('level', 60, { wide: 10 });
  go('ridge', 70, { ...shape('ridge', [0, -1, 2]), wide: 10, edge_left: rail, edge_right: rail });
  go('bank_left', 126, { turn: 180, ...shape('bank', [0, 4.5, 2.6], { bank_side: 'left' }) });
  go('sheet', 75, shape('sheet', [0, 1.4, 2]));
  go('tunnel', 85, { ...shape('tunnel_floor', [0, 3, 2.6]), wide: 9, roof: [{ from: 0.12, to: 0.88, height: 9 }] });
  // ---- 3. surfaces and edges
  plain();
  pad(3, 'Surfaces and edges', 12, ['every surface in strips', 'wall', 'soft', 'rail', 'drop', 'back to track'], { wide: 12 });
  const strip = (surface, a, b) => ({ from: 0.1, to: 0.9, surface, lat: [a, b] });
  go('surfaces', 70, { patches: [strip('snow', -12, -7.2), strip('flat', -7.2, -2.4), strip('drift', 2.4, 7.2), strip('sand', 7.2, 12)] });
  go('edge_wall_soft', 45, { edge_right: soft });
  go('edge_rail_drop', 45, { edge_left: rail, edge_right: drop, open_edge: 'right', wide: 10 });
  const quick = Math.tan(14 * RAD);
  go('grip_in', 70, { to: 0, down: quick * 50, wide: 12 });
  sections.push({ number: 3, name: 'Stopping on foot surfaces', piece: 'grip_in', at: 0.1, lat: 0, speed: 20, steady: steady(quick), features: ['friction 0.8 (left), 1.0 (middle) and 1.6 (right)', 'sliding in fast, then standing up'] });
  go('grip', 45, { to: 0, down: 0, patches: [{ from: 0.1, to: 0.9, surface: 'snow', lat: [-12, -4] }, { from: 0.1, to: 0.9, surface: 'grip_10', lat: [-4, 4] }, { from: 0.1, to: 0.9, surface: 'grip_16', lat: [4, 12] }] });
  go('bank_right', 126, { turn: -180, ...shape('bank', [0, 4.5, 2.6], { bank_side: 'right' }) });
  // ---- 4. hills
  steep();
  const W = STEEP, hills = (id, length, waves, turn = 0) => {
    go(`${id}_in`, 30, { to: W });
    go(id, length, { to: W, down: W * length, turn, waves, edge_left: soft, edge_right: soft });
    go(`${id}_out`, 35, { to: 0 });
  };
  pad(4, 'Hills', 20, ['gentle, normal and tall hills', 'curved hills', 'run-outs']);
  hills('hills_gentle', 84, { count: 4, height: 1.2, grow: 0, broad: 0.1 });
  hills('hills_normal', 90, { count: 4, height: 2.1, grow: 0.05, broad: 0.1 });
  hills('hills_tall', 104, { count: 4, height: 3, grow: 0, broad: 0.1 });
  hills('hills_curved', 100, { count: 4, height: 2.1, grow: 0, broad: 0.1 }, 30);
  // ---- 5. turns and speed
  pad(5, 'Turns', 20, ['gentle and tight turns, flat and banked']);
  go('turn_gentle', 63, { turn: 60 });
  go('turn_between', 20);
  go('turn_tight', 42, { turn: 90 });
  go('fast_in', 30, { to: FASTEST, down: (STEEP + FASTEST) * 15 });
  sections.push({ number: 5, name: 'Top speed', piece: 'fast_in', at: 0.1, lat: 0, speed: 30, steady: steady(FASTEST), features: ['top speed', 'tuck', 'slipstream'] });
  go('fast', 240, { to: FASTEST, down: FASTEST * 240 });
  go('fast_out', 60);
  const left = shape('bank', [0, 3.5, 2.6], { bank_side: 'left' }), right = shape('bank', [0, 3.5, 2.6], { bank_side: 'right' });
  go('bank_gentle_r', 63, { turn: 60, ...left });
  go('bank_gentle_l', 63, { turn: -60, ...right });
  go('bank_tight_r', 44, { turn: 90, ...left });
  go('bank_between', 16);
  go('bank_tight_l', 44, { turn: -90, ...right });
  // ---- 6. on foot
  plain();
  pad(6, 'On foot', 8, ['a gap and the bridge beside it', 'a step and its ramp', 'climbs of 9, 13 and 18 degrees', 'room to walk'], { wide: 15 });
  g = 0;
  go('walk', 60, { type: 'walk', surface: 'snow', to: 0, down: 0,
    obstacles: [{ kind: 'gap', at: 0.35, length: 1.3, depth: 0.6, lat: [-15, 8], safe: { lat: [8, 15], how: 'solid bridge' } },
      { kind: 'step', at: 0.7, height: 0.5, lat: [-9, 15], safe: { lat: [-15, -9], how: 'ramp up, 3 m long' } }] });
  go('climbs', 50, { type: 'walk', surface: 'snow', to: 0, down: 0, edge_left: soft, edge_right: soft,
    relief: [[-9.5, 0.8], [0, 1.2], [9.5, 1.7]].map(([lat, height]) => ({ kind: 'mound', at: 0.5, lat, length: 17, width: 9, height })) });
  steep();
  go('rolling', 60, { ...shape('slope', [2, 0, 2]), edge_left: soft, edge_right: soft,
    relief: [{ kind: 'mound', at: 0.3, lat: -5, length: 16, width: 14, height: 0.6 }, { kind: 'dip', at: 0.55, lat: 5, length: 16, width: 14, height: -0.6 }, { kind: 'roll', at: 0.8, lat: 0, length: 16, width: 28, height: 0.4 }] });
  // ---- 7. things in the way
  pad(7, 'Rocks, trees and posts', 15, ['gaps of 2, 3, 4.5 and 6 m']);
  const row = (kind, u, radius, height, gaps, start) => { let l = start; return [...gaps, 0].map(g => { const o = { kind, at: u, lat: r2(l), radius, height }; l += g + 2 * radius; return o; }); };
  go('field', 110, { edge_left: soft, edge_right: soft, obstacles: [
    ...row('rock', 0.25, 1.3, 1.8, [6, 6], -9), ...row('tree', 0.45, 0.7, 6, [4.5, 4.5, 4.5], -9.5),
    ...row('post', 0.65, 0.35, 3, [3, 3, 3, 3], -8), ...row('rock', 0.82, 1, 1.8, [2, 2, 3], -6.5)] });
  plain();
  // (lifts are big launches that win back height)
  lift(1);
  go('u_turn_1', 126, { turn: -180, wide: 12 });
  // ---- 10. items
  steep();
  pad(10, 'Items', 15, ['rows of bubbles', 'a bubble of each item', 'boost pads', 'a long straight'], { wide: 12 });
  const ITEMS = ['mackerel', 'sardines', 'squid', 'snowball', 'pufferfish', 'shrimp', 'ice_crystal'];
  go('items', 240, { bubbles: [
    ...ITEMS.map((set, i) => ({ set, at: 0.1, lat: -9 + i * 3 })),
    ...[0.22, 0.42].map((u, i) => ({ row: `row_${i + 1}`, at: u, lats: [-7.5, -2.5, 2.5, 7.5], strong_lats: [-7.5, 7.5] })) ],
    pads: [{ at: 0.32, lat: 0 }, { at: 0.5, lat: -5 }, { at: 0.5, lat: 5 }] });
  plain();
  // ---- 11. one long slope and one gentle one, each the same angle all the way
  const even = (id, number, name, degrees, length, entry) => {
    const s = Math.tan(degrees * RAD);
    pad(number, name, entry, [`${degrees} degrees for ${length} m`, 'comparing damping']);
    sections.at(-1).steady = steady(s);
    go(`${id}_in`, 24, { to: s, down: s * 12 });
    go(id, length, { to: s, down: s * length });
  };
  even('long_slope', 11, 'Long slope', 12, 260, 5);
  go('long_out', 70, { to: Math.tan(1.5 * RAD), down: (Math.tan(12 * RAD) + Math.tan(1.5 * RAD)) * 10 + Math.tan(1.5 * RAD) * 50 });
  even('gentle_slope', 12, 'Gentle slope', 5, 100, 5);
  go('gentle_out', 40, { to: Math.tan(1.5 * RAD), down: (Math.tan(5 * RAD) + Math.tan(1.5 * RAD)) * 10 + Math.tan(1.5 * RAD) * 20 });
  // ---- 13. small jumps: small, normal (with room both sides) and wide
  steep();
  pad(13, 'Jumps', 15, ['timing a jump', 'small, normal and wide', 'going round one']);
  go('jumps', 170, { jumps: [{ at: 0.28, lat: 0, width: 18, length: 5, height: 0.4 }, { at: 0.55, lat: 0, width: 7, length: 6, height: 0.5 }, { at: 0.82, lat: 0, width: 20, length: 8, height: 0.6 }] });
  plain();
  lift(2);
  go('u_turn_2', 157, { turn: 180, wide: 12 });
  plain();
  // ---- 8. launches: small (with a way round), normal, then huge or three normal ones
  pad(8, 'Launches', 12, ['small (or slide round)', 'normal (the huge one is at the top split)']);
  small();
  go('to_normal', 30, { to: 0, wide: 9 });
  launch('launch_normal', HOP, RISE, RISE_TIME, 'catapult', 'N1', 10);
  go('land_normal', 45, { to: G, down: 8, wide: 12 });
  lift(5);
  lift(6);
  steep();
  // ---- 9. splits, then the crossing after the launch
  pad(9, 'Splits and crossing', 15, ['a split with a wedge', 'a split round an outcrop', 'a crossing'], { wide: 12 });
  go('split_in', 24);
  split('wedge', 120, 12, {}, {}, {}, ['left', 'right']);
  go('joined', 30, { wide: 15 });
  split('outcrop', 84, 2.5, { outcrop: { from: 0.45, to: 0.55 } }, { edge_left: soft, obstacles: [{ kind: 'outcrop', at: 0.5, lat: 8.6, radius: 2.4, height: 3.5 }] }, { edge_right: soft }, ['left', 'right']);
  plain();
  go('upper', 70 + A, { wide: 10 });
  go('under_turn', 189, { turn: -270, ...shape('bank', [0, 3, 2.6], { bank_side: 'right' }) });
  go('under', 90);
  lift(3);
  go('back', B, { wide: 12 });
  go('last_turn', 55, { turn: 90, to: 0 });
  go('choose', 24, { to: 0, down: 0 });
  sections.push({ number: 8, name: 'Huge launch', piece: 'choose', at: 0.3, lat: 4, speed: 12, steady: 0, features: ['right: the huge launch', 'left: three normal ones'] });
  const choose = { x, y, z, joint: at };
  return { joints, pieces, lap, splits, sections, choose, G };

  function lift(n) {
    g = G;
    go(`to_lift_${n}`, 30, { to: 0, wide: 9 });
    launch(`lift_${n}`, LIFT.along, LIFT.rise, LIFT.time, 'big catapult', `U${n}`, 11);
    go(`land_lift_${n}`, 60, { to: G, down: 11, wide: 12 });
  }
  // left: a short hop. Right: a slide round to the same place
  function small() {
    const from = at, S = { x, y, z, h }, half = hw / 2, f = fwd(h), r = [-f[1], f[0]];
    const place = (a, o, d) => { x = r4(S.x + f[0] * a + r[0] * o); z = r4(S.z + f[1] * a + r[1] * o); y = r4(S.y - d); };
    const piece = (id, a, b, length, down, s0, s1, off, width) => pieces.push({ id, type: 'slide', from: a, to: b, surface: 'slide', half_width: width, bank: { gain: 0, max_deg: 0 },
      edge_left: wall, edge_right: wall, checkpoints: [0.4, 0.6], ...flat, points: line(length, 0, down, s0, s1, off) });
    // the hop swings 16 m left, launches, lands, and swings back
    const bend = t => t * t * (3 - 2 * t), AWAY = -16, total = 190, fall = 12;
    place(0, 0, 0);
    piece('hop_in', { joint: from, offset: -half }, { joint: 'h1' }, 70, 1, 0, 0, t => -half + (AWAY + half) * bend(t), half);
    piece('round', { joint: from, offset: half }, { joint: 'h3', offset: half }, total, fall, 0, G, t => half + 8 * Math.sin(Math.PI * t) ** 2, half);
    place(70, AWAY, 1); slope = 0; hw = half; put('h1');
    const tan14 = Math.tan(14 * RAD);
    pieces.push({ id: 'launch_small', type: 'launch', from: { joint: 'h1' }, to: { joint: 'h2' }, launch: { how: 'small ramp', time: 1.5 }, checkpoints: [0, 1] });
    place(95, AWAY, -4); slope = tan14; put('h2');
    piece('hop_out', { joint: 'h2' }, { joint: 'h3', offset: -half }, total - 95, fall + 4, tan14, G, t => (-half - AWAY) * bend(t), half);
    place(total, 0, fall); slope = G; hw = 2 * half; at = put('h3');
    splits.push({ id: 'small', from, to: 'h3', ways: [{ id: 'round', pieces: ['round'], risk: 'safe' }, { id: 'hop', pieces: ['hop_in', 'launch_small', 'hop_out'], risk: 'risky' }] });
    lap.push({ split: 'small' });
  }
}

// Where the last split's ways have to start for the huge launch to come back to M.
const GLIDE_SLOPE = Math.tan(9 * RAD), HOME = 48, GLIDE = 300, RUN = 70;
function close(d) {
  const { joints, pieces, lap, splits } = d, c = d.choose, half = 6, G = d.G;
  const J = (id, x, y, z, slope, w) => { joints[id] = { pos: [r4(x), r4(y), r4(z)], heading: 0, slope: r4(deg(slope)), half_width: w, progress: 0 }; };
  const tan14 = Math.tan(14 * RAD), tan12 = Math.tan(12 * RAD), homeDown = HOME * tan12;
  const bend = t => t * t * (3 - 2 * t);
  const piece = (id, a, b, p0, p1, s0, s1, width, more = {}) => {
    const L = p0[2] - p1[2], down = p0[1] - p1[1], ease = Math.min(20, L / 2), n = Math.round(L / 7), mid = (down - (s0 + s1) * ease / 2) / (L - ease);
    const fall = s => { const q = Math.min(s, ease), b2 = Math.max(0, Math.min(s, L - ease) - ease), e = Math.max(0, s - (L - ease)); return s0 * q + (mid - s0) * q * q / (2 * ease) + mid * b2 + mid * e + (s1 - mid) * e * e / (2 * ease); };
    pieces.push({ id, type: 'slide', from: a, to: b, surface: 'slide', half_width: width, bank: { gain: 0, max_deg: 0 }, edge_left: wall, edge_right: wall, checkpoints: [0.4, 0.6], ...flat, ...more,
      points: Array.from({ length: n + 1 }, (_, i) => { const t = i / n; return [r4(p0[0] + (p1[0] - p0[0]) * bend(t)), r4(p0[1] - fall(L * t)), r4(p0[2] - L * t)]; }) });
  };
  const fly = (id, a, b, time, how) => pieces.push({ id, type: 'launch', from: { joint: a }, to: { joint: b }, launch: { how, time }, checkpoints: [0, 1] });
  // M is at 0,0,0 facing 0; R is HOME before it
  const R = [0, homeDown, HOME], hugeX = c.x + half, AWAY = c.x - 75;
  const Lh = [hugeX, c.y, c.z - RUN], Jh = [hugeX, c.y + HUGE.rise, Lh[2] - HUGE.along];
  const G2 = [half, 0, 0];
  J('R', ...R, tan12, 12); J('Lh', ...Lh, 0, half); J('Jh', ...Jh, tan14, 13);
  piece('huge_in', { joint: c.joint, offset: half }, { joint: 'Lh' }, [c.x + half, c.y, c.z], Lh, 0, 0, half);
  fly('launch_huge', 'Lh', 'Jh', HUGE.time, 'huge catapult');
  piece('land_huge', { joint: 'Jh' }, { joint: 'R', offset: half }, Jh, [R[0] + half, R[1], R[2]], tan14, tan12, [[0, 13], [0.5, 10], [1, half]]);
  // three normal launches, well to the left of the huge flight
  const run = 130, along = 60, gap = 55, lost = 7, top = R[1] + (c.z - run - 3 * along - 2 * gap - HOME) * GLIDE_SLOPE, each = (top - c.y + 2 * lost) / 3;
  let z = c.z - run, y = c.y;
  J('n1', AWAY, y, z, 0, half);
  piece('normal_in', { joint: c.joint, offset: -half }, { joint: 'n1' }, [c.x - half, c.y, c.z], [AWAY, y, z], 0, 0, half);
  const names = ['normal_in'];
  for (let k = 1; k <= 3; k++) {
    z -= along; y += each; J(`t${k}`, AWAY, y, z, tan14, half + 2);
    fly(`launch_step_${k}`, k === 1 ? 'n1' : `n${k}`, `t${k}`, 3.1, 'catapult'); names.push(`launch_step_${k}`);
    if (k < 3) {
      J(`n${k + 1}`, AWAY, y - lost, z - gap, 0, half);
      piece(`step_${k}`, { joint: `t${k}` }, { joint: `n${k + 1}` }, [AWAY, y, z], [AWAY, y - lost, z - gap], tan14, 0, [[0, half + 2], [1, half]]);
      names.push(`step_${k}`); z -= gap; y -= lost;
    }
  }
  piece('normal_out', { joint: 't3' }, { joint: 'R', offset: -half }, [AWAY, y, z], [R[0] - half, R[1], R[2]], tan14, tan12, [[0, half + 2], [0.5, half], [1, half]]);
  names.push('normal_out');
  splits.push({ id: 'top', from: c.joint, to: 'R', ways: [{ id: 'normal', pieces: names, risk: 'safe' }, { id: 'huge', pieces: ['huge_in', 'launch_huge', 'land_huge'], risk: 'risky' }] });
  lap.push({ split: 'top' }, 'home');
  joints.M.slope = 12;
  piece('home', { joint: 'R' }, { joint: 'M' }, R, [0, 0, 0], tan12, tan12, 12);
  // the start: a platform and a slip road that runs onto the last straight from the right
  const bendR = 34, n = 8, slip = Array.from({ length: n + 1 }, (_, i) => { const a = (1 - i / n) * Math.PI / 2; const zz = bendR * Math.sin(a); return [r4(bendR * (1 - Math.cos(a))), r4(zz * tan12), r4(zz)]; });
  const [dx, dy, dz] = slip[0];
  joints.D0 = { pos: [dx, dy, dz], heading: -90, slope: 1, half_width: 9 };
  joints.P1 = { pos: [dx, r4(dy + 1.6), dz], heading: -90, slope: 0, half_width: 9 };
  joints.P0 = { pos: [r4(dx + 12), r4(dy + 1.6), dz], heading: -90, slope: 0, half_width: 9 };
  pieces.unshift({ id: 'platform', type: 'start', surface: 'snow', from: { joint: 'P0' }, to: { joint: 'P1' }, half_width: 9, ...flat, edge_left: wall, edge_right: wall, once: true, checkpoints: [], points: [joints.P0.pos, [r4(dx + 6), r4(dy + 1.6), dz], joints.P1.pos] },
    { id: 'drop_in', type: 'slide', surface: 'slide', from: { joint: 'D0' }, to: { joint: 'M' }, half_width: [[0, 9], [1, 12]], bank: { gain: 0, max_deg: 0 }, ...flat, edge_left: wall, edge_right: wall, once: true, checkpoints: [], points: slip });
  d.sections.unshift({ number: 1, name: 'Start and run-up', piece: 'platform', at: 0.333, lat: 0, speed: 0, steady: steady(G), features: ['start platform', 'slip road', 'lap line'] });
  d.sections.sort((a, b) => a.number - b.number);
  return { huge: Jh, R, glide: Jh[2] - HOME, drop: Jh[1] - R[1], each };
}

// solve for the plain slope and the two plain straights
let G = 0.075, A = 20, B = 150, d;
for (let k = 0; k < 300; k++) {
  d = make(G, A, B);
  const want = { x: -6, z: HOME + GLIDE + HUGE.along + RUN, y: HOME * Math.tan(12 * RAD) + GLIDE * GLIDE_SLOPE - HUGE.rise };
  const ex = d.choose.x - want.x, ez = d.choose.z - want.z, ey = d.choose.y - want.y;
  if (Math.abs(ex) + Math.abs(ey) + Math.abs(ez) < 0.0005) break;
  A = A - ez; B = B + ex; G = G + ey / 3000;
}
if (A < -20 || B < 20 || G < 0.06 || G > 0.2) console.log('PROBLEM  it only closes with', { A, B, G });
d.joints[d.choose.joint].half_width = 12;
const closed = close(d);

const course = { id: 'dev_track', name: 'Test track', laps: 3, playable: false,
  surfaces: { grip_10: { walk: true, friction: 1, brake: 0.35, foot_grip: 1, look: 'snow' }, grip_16: { walk: true, friction: 1.6, brake: 0.35, foot_grip: 1, look: 'snow' }, snow: { walk: true, friction: 0.8, brake: 0.35, foot_grip: 1, look: 'snow' }, sand: { walk: true, friction: 0.8, brake: 0.35, foot_grip: 0.8, look: 'snow' },
    flat: { walk: true, friction: 0.35, brake: 0.35, foot_grip: 1, look: 'snow' }, drift: { walk: false, friction: 0.45, brake: 0.35, foot_grip: 1, look: 'snow' } },
  joints: d.joints, pieces: d.pieces, splits: d.splits, lap: d.lap, start: ['platform', 'drop_in'], lap_line: { joint: 'M' }, sections: d.sections,
  chick: { none: 'not on the test track' } };
const plans = load(), numbers_extra = { wave_times: plans.numbers.wave_times || { value: { speeds: [16, 26], nothing: [8, 6], good: [6, 5], metres: 120 }, from: 'made up' } };

// progress: each piece's time in the planner's sums, averaged over the ways
const c = build({ ...plans, numbers: { ...plans.numbers, ...numbers_extra }, courses: [structuredClone(course)] }, 'dev_track');
const sum = {}, seen = {};
for (const l of laps(c)) { const run = rideLap(c, l.pieces, {}); if (!Number.isFinite(run.time)) console.log('PROBLEM  the sums get stuck:', run.stuck); for (const p of l.pieces) if (run.per[p]) { sum[p] = (sum[p] || 0) + run.per[p].time; seen[p] = (seen[p] || 0) + 1; } }
const mean = p => (sum[p] || 1) / (seen[p] || 1);
let t = 0;
const at = {};
for (const step of course.lap) {
  if (typeof step === 'string') { at[c.byId[step].from.joint] = t; t += mean(step); continue; }
  const s = course.splits.find(q => q.id === step.split), times = s.ways.map(w => w.pieces.reduce((n, p) => n + mean(p), 0)), avg = times.reduce((a, b) => a + b) / times.length;
  at[s.from] = t;
  s.ways.forEach((w, k) => { let on = 0; for (const p of w.pieces) { if (on) at[c.byId[p].from.joint] = t + on / times[k] * avg; on += mean(p); } });
  t += avg;
}
for (const j in at) course.joints[j].progress = r4(at[j] / t);

// anything closer than it should be to something it doesn't join
const track = c.pieces.filter(p => p.type !== 'launch'), close2 = {};
const joined = (p, q) => [p.from.joint, p.to.joint].some(j => [q.from.joint, q.to.joint].includes(j));
const near = (p, q) => (c.pieces.some(r => r.type !== 'launch' && joined(p, r) && (joined(r, q) || (r.length < 40 && c.pieces.some(o => o.type !== 'launch' && joined(r, o) && joined(o, q)))))) || [p.from.joint, p.to.joint].some(j => [q.from.joint, q.to.joint].includes(j)) || (c.splits.some(s => s.ways.some(w => w.pieces.includes(p.id)) && s.ways.some(w => w.pieces.includes(q.id))));
for (let i = 0; i < track.length; i++) for (let k = i + 1; k < track.length; k++) {
  const p = track[i], q = track[k]; if (near(p, q) || p.type === 'start') continue;
  for (let a = 0; a < p.line.length; a += 4) for (let b = 0; b < q.line.length; b += 4) {
    const u = p.line[a], v = q.line[b], room = Math.hypot(u.pos[0] - v.pos[0], u.pos[2] - v.pos[2]) - u.hw - v.hw, up = Math.abs(u.pos[1] - v.pos[1]);
    if (room < 12 && up < 10) { const key = `${p.id} and ${q.id}`; if (!close2[key] || room < close2[key][0]) close2[key] = [r2(room), r2(up)]; }
  }
}
for (const [k, [room, up]] of Object.entries(close2)) console.log(`PROBLEM  ${k}: ${room} m apart, ${up} m up or down`);
fs.writeFileSync(new URL('../tests/dev_track_plan.json', import.meta.url), JSON.stringify({ numbers_extra, courses: [course] }, null, 1) + '\n');
console.log(`dev_track: ${course.pieces.length} pieces, about ${t.toFixed(0)} s a lap; plain slope ${deg(G).toFixed(1)} degrees, plain straights ${A.toFixed(1)} and ${B.toFixed(1)} m; the huge launch's landing runs ${closed.glide.toFixed(0)} m down ${closed.drop.toFixed(0)} m; each of the three rises ${closed.each.toFixed(0)} m`);
