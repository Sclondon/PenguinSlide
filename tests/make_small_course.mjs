// Writes tests/small_course.json: a made-up course for tests/track_test.gd, in the planner's
// format. It isn't in the game. It has one of everything: a slip road, a normal split, a bank
// turn, a wide open slope with mounds, obstacles and soft edges (passing under the landing),
// a split round an outcrop, a wave section, a step and a gap on foot, a roof and one launch.
//
//     node tests/make_small_course.mjs
//     node tools/make_courses.mjs tests/small_course.json tests/small_course_data.json
import fs from 'node:fs';

const RAD = Math.PI / 180, r2 = x => Math.round(x * 100) / 100;
const joints = {}, pieces = [];
let x = 0, z = 0, y = 130, h = 0, dist = 0;

function joint(id, slope, half_width, progress) { joints[id] = { pos: [r2(x), r2(y), r2(z)], heading: h, slope, half_width, progress }; return id; }
const fwd = a => [Math.sin(a * RAD), -Math.cos(a * RAD)];
// The points of a straight or a bend (degrees, + right), `drop` metres down in all.
function line(length, turn, drop, sway = () => 0, off = [0, 0]) {
  const n = Math.max(2, Math.round(length / 9)), out = [], r = turn ? length / (turn * RAD) : 0;
  for (let i = 0; i <= n; i++) {
    const t = i / n, a = h + turn * t, f = fwd(h), rt = [-f[1], f[0]];
    const ahead = turn ? r * Math.sin(turn * t * RAD) : length * t, side = turn ? r * (1 - Math.cos(turn * t * RAD)) : 0;
    const q = fwd(a), o = off[0] + (off[1] - off[0]) * t + sway(t);
    out.push([r2(x + f[0] * ahead + rt[0] * side - q[1] * o), r2(y - drop * t), r2(z + f[1] * ahead + rt[1] * side + q[0] * o)]);
  }
  return out;
}
function go(length, turn, drop) { const p = line(length, turn, drop).at(-1); [x, , z] = p; y -= drop; h += turn; dist += length; }
const shape = (...at) => Object.fromEntries(at.map(([cross_deg, side_height, curve], i) => [['start', 'middle', 'end'][i], { cross_deg, side_height, curve }]));
const add = p => pieces.push({ surface: 'slide', checkpoints: [0.3, 0.7], bank: { gain: 9, max_deg: 8 }, ...p });

joint('J', 14, 10, 0.95);
add({ id: 'land', type: 'slide', from: { joint: 'J' }, to: { joint: 'M' }, half_width: [[0, 10], [1, 10.5]], points: line(23, 0, 5.2) }); go(23, 0, 5.2);
joint('M', 12, 10.5, 0);
add({ id: 'main_1', type: 'slide', from: { joint: 'M' }, to: { joint: 'S1' }, half_width: [[0, 10.5], [1, 12]], points: line(15, 0, 2.8) }); go(15, 0, 2.8);
joint('S1', 9, 12, 0.03);
const bend = 94.25, sway = k => t => k * Math.sin(Math.PI * t) ** 2;
add({ id: 'a_out', type: 'slide', from: { joint: 'S1', offset: -6 }, to: { joint: 'R1', offset: -6 }, half_width: 6, points: line(bend, 90, 14, sway(-11), [-6, -6]),
  bubbles: [{ set: 'ice_crystal', at: 0.5, lat: -2 }] });
add({ id: 'a_in', type: 'slide', from: { joint: 'S1', offset: 6 }, to: { joint: 'R1', offset: 6 }, half_width: 6, points: line(bend, 90, 14, sway(8), [6, 6]), patches: [{ from: 0.4, to: 0.6, surface: 'drift', lat: [-6, 1] }] });
go(bend, 90, 14);
joint('R1', 8, 12, 0.2);
add({ id: 'main_2', type: 'slide', from: { joint: 'R1' }, to: { joint: 'B1' }, half_width: [[0, 12], [1, 10]], points: line(20, 0, 2.6), bubbles: [{ row: 'row_1', at: 0.6, lats: [-6, -2, 2, 6], strong_lats: [-6, 6] }] }); go(20, 0, 2.6);
joint('B1', 6, 10, 0.25);
add({ id: 'bank_turn', type: 'slide', from: { joint: 'B1' }, to: { joint: 'B2' }, half_width: 10, bank: { gain: 0, max_deg: 0 },
  profile: 'bank', bank_side: 'left', profile_numbers: shape([0, 0, 2.6], [0, 4.5, 2.6], [0, 0, 2.6]), points: line(125.7, 180, 14) }); go(125.7, 180, 14);
joint('B2', 9, 10, 0.42);
add({ id: 'open_slope', type: 'slide', from: { joint: 'B2' }, to: { joint: 'S2' }, half_width: [[0, 10], [0.2, 15], [1, 15]], bank: { gain: 0, max_deg: 0 }, edge_left: { type: 'soft', width: 4 }, edge_right: { type: 'soft', width: 4 },
  profile: 'slope', profile_numbers: shape([0, 0, 2], [4, 0, 2], [0, 0, 2]),
  relief: [{ kind: 'mound', at: 0.4, lat: -6, length: 16, width: 12, height: 0.9 }, { kind: 'dip', at: 0.62, lat: 5, length: 14, width: 12, height: -0.7 }, { kind: 'roll', at: 0.82, lat: 0, length: 18, width: 28, height: 0.5 }],
  obstacles: [{ kind: 'rock', at: 0.3, lat: 3, radius: 1.4, height: 2.2, surface: 'ground' }, { kind: 'rock', at: 0.55, lat: -8, radius: 1.8, height: 2.6, surface: 'ground' }],
  points: line(120, 0, 24) }); go(120, 0, 24);
joint('S2', 10, 15, 0.58);
add({ id: 'b_left', type: 'slide', from: { joint: 'S2', offset: -7.5 }, to: { joint: 'R2', offset: -7.5 }, half_width: 7.5, bank: { gain: 0, max_deg: 0 }, edge_left: { type: 'soft', width: 4 }, profile: 'slope', profile_numbers: shape([0, 0, 2], [0, 0, 2], [0, 0, 2]), points: line(72, 0, 12, sway(-2.5), [-7.5, -7.5]),
  obstacles: [{ kind: 'outcrop', at: 0.5, lat: 8.5, radius: 2.4, height: 3.5, surface: 'ground' }] });
add({ id: 'b_right', type: 'slide', from: { joint: 'S2', offset: 7.5 }, to: { joint: 'R2', offset: 7.5 }, half_width: 7.5, bank: { gain: 0, max_deg: 0 }, edge_right: { type: 'soft', width: 4 }, profile: 'slope', profile_numbers: shape([0, 0, 2], [0, 0, 2], [0, 0, 2]), points: line(72, 0, 12, sway(2.5), [7.5, 7.5]) });
go(72, 0, 12);
joint('R2', 9, 15, 0.69);
add({ id: 'main_3', type: 'slide', from: { joint: 'R2' }, to: { joint: 'W1' }, half_width: [[0, 15], [0.7, 9], [1, 9]], points: line(47.1, -90, 8) }); go(47.1, -90, 8);
joint('W1', 12, 9, 0.75);
add({ id: 'hills', type: 'wave', from: { joint: 'W1' }, to: { joint: 'W2' }, half_width: 9, waves: { count: 4, height: 2, grow: 0.04, broad: 0.1 }, points: line(88, 0, 18.7) }); go(88, 0, 18.7);
joint('W2', 10, 9, 0.84);
add({ id: 'cave', type: 'slide', from: { joint: 'W2' }, to: { joint: 'C1' }, half_width: 8, half_width: [[0, 9], [0.3, 8], [0.7, 8], [1, 9]], roof: [{ from: 0.15, to: 0.9, height: 9 }], open_edge: 'right', points: line(47.1, -90, 6) }); go(47.1, -90, 6);
joint('C1', 5, 9, 0.88);
const run = -x - 47.1 / (Math.PI / 2); // so the last turn comes out in line with the landing
add({ id: 'run', type: 'slide', from: { joint: 'C1' }, to: { joint: 'C2' }, half_width: 9, points: line(run, 0, 7) }); go(run, 0, 7);
joint('C2', 4, 9, 0.9);
add({ id: 'last_turn', type: 'slide', from: { joint: 'C2' }, to: { joint: 'F1' }, half_width: 9, points: line(47.1, -90, 2.5) }); go(47.1, -90, 2.5);
joint('F1', 0, 9, 0.91);
add({ id: 'flat', type: 'walk', surface: 'snow', bank: undefined, from: { joint: 'F1' }, to: { joint: 'L' }, half_width: 9, points: line(26, 0, 0),
  obstacles: [{ kind: 'gap', at: 0.35, length: 1.3, depth: 0.6, lat: [-9, 4], safe: { lat: [4, 9], how: 'solid bridge' } },
    { kind: 'step', at: 0.75, height: 0.5, lat: [-4, 9], safe: { lat: [-9, -4], how: 'ramp up, 3 m long' } }] }); go(26, 0, 0);
// the launch straightens what rounding there is: its pad is exactly in line with the landing
x = 0;
joint('L', 0, 9, 0.92); joints.L.heading = h = 0; joints.F1.heading = 0;
pieces.push({ id: 'launch', type: 'launch', from: { joint: 'L' }, to: { joint: 'J' }, launch: { how: 'catapult', time: 4.2 }, checkpoints: [0, 1] });

// the start: a platform, a drop and a slip road, well clear of the flight
const R = 30, zM = joints.M.pos[2], s0 = { x: R, z: zM + R, h: -90 };
joints.D0 = { pos: [s0.x, 0, s0.z], heading: s0.h, slope: 8, half_width: 9 };
const M = joints.M.pos, plane = zz => M[1] + (zz - M[2]) * Math.tan(13 * RAD);
const slip = Array.from({ length: 8 }, (_, i) => { const a = (90 - i * 90 / 7) * RAD; return [r2(R - R * Math.cos(a)), 0, r2(zM + R * Math.sin(a))]; });
slip.forEach((q, i) => { q[1] = r2(plane(q[2])); });
slip.at(-1)[1] = M[1]; joints.D0.pos[1] = slip[0][1]; joints.D0.slope = 5;
const b = fwd(s0.h), P1 = [s0.x, r2(slip[0][1] + 1.6), s0.z], P0 = [r2(s0.x - b[0] * 12), P1[1], r2(s0.z - b[1] * 12)];
joints.P1 = { pos: P1, heading: s0.h, slope: 0, half_width: 9 };
joints.P0 = { pos: P0, heading: s0.h, slope: 0, half_width: 9 };
pieces.unshift(
  { id: 'platform', type: 'start', surface: 'snow', from: { joint: 'P0' }, to: { joint: 'P1' }, half_width: 9, once: true, checkpoints: [], points: [P0, [r2((P0[0] + P1[0]) / 2), P0[1], r2((P0[2] + P1[2]) / 2)], P1] },
  { id: 'drop_in', type: 'slide', surface: 'slide', from: { joint: 'D0' }, to: { joint: 'M' }, half_width: [[0, 9], [1, 10.5]], profile: 'flat', bank: { gain: 0, max_deg: 0 }, once: true, checkpoints: [], points: slip });

const course = {
  id: 'small', name: 'Small test course', laps: 3, playable: false,
  surfaces: { snow: { walk: true, friction: 0.8, brake: 0.35, foot_grip: 1, look: 'snow' }, drift: { walk: false, friction: 0.45, brake: 0.35, foot_grip: 1, look: 'snow' } },
  joints, pieces,
  splits: [
    { id: 'split_1', from: 'S1', to: 'R1', ways: [{ id: 'out', pieces: ['a_out'], risk: 'safe' }, { id: 'in', pieces: ['a_in'], risk: 'item' }] },
    { id: 'split_2', from: 'S2', to: 'R2', outcrop: { from: 0.45, to: 0.55 }, ways: [{ id: 'left', pieces: ['b_left'], risk: 'safe' }, { id: 'right', pieces: ['b_right'], risk: 'safe' }] },
  ],
  lap: ['main_1', { split: 'split_1' }, 'main_2', 'bank_turn', 'open_slope', { split: 'split_2' }, 'main_3', 'hills', 'cave', 'run', 'last_turn', 'flat', 'launch', 'land'],
  start: ['platform', 'drop_in'], lap_line: { joint: 'M' }, chick: { piece: 'main_2', at: 0.5, lat: 14 },
};
const out = { numbers_extra: { wave_times: { value: { speeds: [16, 26], nothing: [8, 6], good: [6, 5], metres: 120 }, from: 'made up, for this test course only' } }, courses: [course] };
fs.writeFileSync(new URL('./small_course.json', import.meta.url), JSON.stringify(out, null, 1) + '\n');
console.log(`small_course.json: ${dist.toFixed(0)} m a lap, from ${joints.J.pos[1]} down to ${r2(y)} m, pad at ${joints.L.pos}`);
