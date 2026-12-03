// Part of make_courses.mjs: what each piece is like across its width, and where pieces share
// one floor. The game only blends the numbers made here, so a change to how the planner
// writes a profile, an edge, a mound or an obstacle only has to be made in this file.

// How far each change of shape or edge is spread out (metres).
const BLEND = 10, EDGE_BLEND = 8;
// A wedge starts where two ways are this far apart, or where the floor between them would
// have to lean more than this.
const APART = 1.2, LEAN = 1 / 6;
// The cross-section, as numbers that any two shapes can be blended by:
//   tilt                   rise per metre to the right
//   rise_left, rise_right  how far that side stands above the middle (below, if negative)
//   curve                  how it rises: share of the half width ^ curve
const SHAPE = ['tilt', 'rise_left', 'rise_right', 'curve'];
const TROUGH = { cross_deg: 0, side_height: 3.2, curve: 2.6 }, FLAT = { cross_deg: 0, side_height: 0, curve: 2 };
// lip: how high the edge stands; soft: rideable slow strip; rim: solid width outside the
// floor; fence: how tall the unseen fence is.
const EDGES = {
  wall: { lip: 1.3, soft: 0, rim: 2.8, fence: 9 },
  soft: { lip: 0.4, soft: 4, rim: 1.2, fence: 9 },
  rail: { lip: 0.7, soft: 0, rim: 0.4, fence: 2.5 },
  drop: { lip: 0, soft: 0, rim: 0.3, fence: 0 },
};
// An outcrop between two ways: how tall it stands, and how far it reaches from each.
const ROCK_HIGH = 1.8, ROCK_REACH = 10;
const PARTS = ['lip', 'soft', 'rim', 'fence'];

const r3 = x => Math.round(x * 1000) / 1000;
const r5 = x => Math.round(x * 100000) / 100000;
const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const smooth = x => { x = clamp(x, 0, 1); return x * x * (3 - 2 * x); };

const KINDS = ['trough', 'slope', 'flat', 'ridge', 'bank', 'sheet', 'tunnel_floor'];
function profileAt(p, u, lack, bad) {
  const kind = p.profile || (p.type === 'slide' || p.type === 'wave' ? 'trough' : 'flat');
  if (!KINDS.includes(kind)) bad(`${p.id}: unknown profile "${kind}"`);
  if (kind === 'bank' && !['left', 'right'].includes(p.bank_side)) bad(`${p.id}: no bank_side`);
  const N = p.profile_numbers || (kind === 'trough' ? { start: TROUGH, middle: TROUGH, end: TROUGH } : { start: FLAT, middle: FLAT, end: FLAT });
  if (p.profile && !p.profile_numbers && kind !== 'flat') lack(p.id, 'profile_numbers');
  const num = name => {
    const [a, b, k] = u < 0.5 ? ['start', 'middle', u * 2] : ['middle', 'end', u * 2 - 1];
    for (const q of [a, b]) if (typeof N[q]?.[name] !== 'number') { bad(`${p.id}: no profile_numbers.${q}.${name}`); return 0; }
    return N[a][name] + (N[b][name] - N[a][name]) * smooth(k);
  };
  const high = num('side_height');
  if (high && num('curve') < 1.5) bad(`${p.id}: a curve under 1.5 leaves a crease down the middle`);
  return {
    tilt: -Math.tan(num('cross_deg') * Math.PI / 180), curve: num('curve'),
    rise_left: kind === 'bank' && p.bank_side !== 'left' ? 0 : high, rise_right: kind === 'bank' && p.bank_side !== 'right' ? 0 : high,
  };
}

function edgeOf(p, side, bad) {
  const e = p[`edge_${side}`] || (p.open_edge === side || p.open_edge === 'both' ? 'drop' : 'wall');
  const kind = typeof e === 'string' ? e : e.type;
  if (!EDGES[kind]) { bad(`${p.id}: unknown edge "${kind}"`); return { ...EDGES.wall, kind: 'wall' }; }
  // height: how high the edge stands (its lip), in place of the kind's own (the level editor's)
  return { ...EDGES[kind], ...(e.width !== undefined && kind === 'soft' ? { soft: e.width } : {}), ...(typeof e.height === 'number' ? { lip: e.height } : {}), kind };
}

export function shape({ c, pieces, names, lapJoint, lack, bad }) {
  const track = pieces.filter(p => p.type !== 'launch');
  for (const p of track) {
    p.n = p.heading.length; p.step = p.length / (p.n - 1);
    p.at = i => ({ x: p.pos[i * 3], y: p.pos[i * 3 + 1], z: p.pos[i * 3 + 2], fx: Math.sin(p.heading[i]), fz: -Math.cos(p.heading[i]) });
    p.S = p.heading.map((_, i) => profileAt(p, i / (p.n - 1), i ? () => {} : lack, i ? () => {} : bad));
    p.flat = p.heading.map(() => 1);
    p.E = {};
    for (const side of ['left', 'right']) {
      const e = edgeOf(p, side, bad);
      p[`edge_${side}`] = e.kind;
      (p.own ||= {})[side] = e;
      p.E[side] = p.heading.map(() => ({ ...e }));
    }
  }
  const val = (list, s, p) => { const f = clamp(s / p.step, 0, p.n - 1), i = Math.min(Math.floor(f), p.n - 2); return list[i] + (list[i + 1] - list[i]) * (f - i); };
  // the game's own way of finding a place on a piece (track_map.gd)
  const project = (p, x, z, hint) => {
    let i = clamp(Math.floor(hint / p.step), 0, p.n - 2), a, b, last = 0;
    for (let k = 0; k < p.n; k++) {
      const A = p.at(i), B = p.at(i + 1);
      a = (x - A.x) * A.fx + (z - A.z) * A.fz; b = (x - B.x) * B.fx + (z - B.z) * B.fz;
      if (a < 0 && i > 0 && last <= 0) { i--; last = -1; } else if (b > 0 && i < p.n - 2 && last >= 0) { i++; last = 1; } else break;
    }
    const A = p.at(i), B = p.at(i + 1);
    let t = a < 0 || b > 0 || a - b < 1e-6 ? (a < 0 ? 0 : 1) : a / (a - b), s = (i + t) * p.step;
    if (a < 0) s += a; else if (b > 0) s += b;
    let fx = A.fx + (B.fx - A.fx) * t, fz = A.fz + (B.fz - A.fz) * t; const l = Math.hypot(fx, fz); fx /= l; fz /= l;
    const px = x - (A.x + (B.x - A.x) * t), pz = z - (A.z + (B.z - A.z) * t);
    return { s, lat: -px * fz + pz * fx, y: A.y + (B.y - A.y) * t };
  };

  // ---- where pieces meet
  const aprons = [];
  const at = (p, end) => (end === 'from' ? 0 : p.n - 1);
  // multiplies a piece's shape down to flat, from its start to `to` (or its end), then back
  const flatten = (p, end, until, blend = BLEND) => p.flat.forEach((x, i) => {
    const s = end === 'from' ? i * p.step : p.length - i * p.step;
    p.flat[i] = Math.min(x, smooth((s - until) / blend));
  });
  const starts = new Set(track.filter(p => !p.lap).map(p => p.id));
  names.forEach((name, j) => {
    const into = track.filter(p => p.to === j), out = track.filter(p => p.from === j);
    const launch = pieces.find(p => p.type === 'launch' && p.from === j), land = pieces.find(p => p.type === 'launch' && p.to === j);
    if (launch) into.forEach(p => flatten(p, 'to', Math.min(4, p.length * 0.4), Math.min(BLEND, p.length * 0.5)));
    if (land) out.forEach(p => flatten(p, 'from', Math.min(14, p.length)));
    for (const [list, end, other] of [[out, 'from', into], [into, 'to', out]]) {
      const ways = list.filter(p => p.lap), slips = list.filter(p => !p.lap);
      if (ways.length > 1) {
        other.forEach(p => flatten(p, end === 'from' ? 'to' : 'from', Math.min(2, p.length * 0.3)));
        ways.sort((a, b) => a[`${end}_offset`] - b[`${end}_offset`]);
        if (ways.length > 3) bad(`joint ${name}: ${ways.length} ways meet; only 2 or 3 can`);
        const ref = ways.length === 3 ? 1 : 0;
        for (let k = 0; k < ways.length; k++) if (k !== ref) seam(ways[ref], ways[k], end, Math.sign(k - ref), name);
      }
      for (const slip of slips) if (ways.length && end === 'to') merge(slip, ways[0], name, other);
    }
  });

  // Two ways side by side: the line down the middle of them, from the joint to the wedge.
  function seam(A, B, end, side, name) {
    const split = A.split >= 0 ? c.splits[A.split] : null;
    const whole = !!(split && (split.shared || split.outcrop));
    if (whole && end === 'to') return; // the split's own seam runs the whole way
    const rows = [], half = (p, sgn, s) => val(sgn > 0 ? p.half_right : p.half_left, s, p);
    let hint = end === 'from' ? 0 : B.length, nose = false, biggest = 0;
    for (let k = 0; k < A.n; k++) {
      const i = end === 'from' ? k : A.n - 1 - k, q = A.at(i), sA = i * A.step, hA = half(A, side, sA);
      let lat = side * hA, m, dA = 0, dB = 0;
      for (let t = 0; t < 30; t++) {
        m = project(B, q.x - q.fz * lat, q.z + q.fx * lat, hint);
        dA = side * lat - hA; dB = -side * m.lat - half(B, -side, m.s);
        lat += side * (dB - dA) / 2;
      }
      m = project(B, q.x - q.fz * lat, q.z + q.fx * lat, hint);
      if (k === 0) m.s = end === 'from' ? 0 : B.length;
      else if (end === 'from' ? m.s <= rows[rows.length - 1][2] : m.s >= rows[rows.length - 1][2]) break;
      hint = m.s;
      rows.push([r5(sA), r5(lat), r5(m.s), r5(m.lat)]);
      const gap = dA + dB, dy = Math.abs(m.y - q.y), reach = APART + Math.max(0, APART - gap);
      biggest = Math.max(biggest, dy);
      if (!whole && k >= 2 && (gap >= APART || dy > reach * LEAN)) { nose = true; break; }
      if (end === 'from' ? m.s >= B.length - 0.5 : m.s <= 0.5) break;
    }
    const last = rows[rows.length - 1], reachOf = (p, s) => (end === 'from' ? s : p.length - s);
    if (!whole && !nose) bad(`joint ${name}: ${A.id} and ${B.id} never come apart`);
    let decide = [last[0], last[2]];
    if (whole) {
      const o = split.outcrop;
      if (o) decide = [A.length * o.from, B.length * o.from]; else lack(split.id, 'outcrop.from (where the ways of a shared slope are decided)');
      last[0] = A.length; last[2] = B.length; last[1] = r5(side * half(A, side, A.length)); last[3] = r5(-side * half(B, -side, B.length));
      for (const p of [A, B]) { flatten(p, 'from', 2); flatten(p, 'to', 2); }
    } else for (const [p, s] of [[A, last[0]], [B, last[2]]]) flatten(p, end, reachOf(p, s) + 1);
    aprons.push({ id: aprons.length, kind: 'ways', end, a: pieces.indexOf(A), b: pieces.indexOf(B), side, rows, whole, decide: decide.map(r3), nose: [r3(reachOf(A, last[0])), r3(reachOf(B, last[2]))], apart: r3(biggest) });
    for (const [p, sgn, ks, kl] of [[A, side, 0, 1], [B, -side, 2, 3]]) {
      const key = sgn > 0 ? 'right' : 'left', sorted = rows.map(r => [r[ks], sgn * r[kl]]).sort((x, y) => x[0] - y[0]);
      const until = reachOf(p, p === A ? last[0] : last[2]);
      p[`floor_${key}`] ||= (sgn > 0 ? p.half_right : p.half_left).slice();
      const floor = p[`floor_${key}`];
      const rocky = !!split?.divider && p[`edge_${key}`] !== 'drop';
      let wide = 0;
      for (let i = 0; i < p.n; i++) {
        const s = i * p.step, d = reachOf(p, s);
        if (d <= until + 1e-6) {
          let k = 0; while (k < sorted.length - 2 && s > sorted[k + 1][0]) k++;
          const [a, b] = [sorted[k], sorted[k + 1]];
          floor[i] = r3(a[1] + (b[1] - a[1]) * clamp((s - a[0]) / Math.max(1e-6, b[0] - a[0]), 0, 1));
          Object.assign(p.E[key][i], { lip: 0, soft: 0, rim: 0, fence: 0, shared: 1 });
        }
      }
      // how far the shared floor goes past this way's own edge at the tip itself, which is
      // usually between two samples
      wide = sgn * last[kl] - half(p, sgn, end === 'from' ? until : p.length - until);
      if (!whole) for (let i = 0; i < p.n; i++) {
        const d = reachOf(p, i * p.step) - until;
        if (d <= 1e-6 || (d > 14 && !rocky) || p.E[key][i].shared) continue;
        // past the wedge: back to its own width, with a fence from the very tip
        const own = (sgn > 0 ? p.half_right : p.half_left)[i];
        const e = p.E[key][i], q = p.at(i), other = p === A ? B : A, s = i * p.step, edge = sgn * own;
        const m = project(other, q.x - q.fz * edge, q.z + q.fx * edge, clamp(end === 'from' ? s : other.length - (p.length - s), 0, other.length));
        // each has half of the gap between their own edges, for any extra floor and then its
        // edge, so neither can ever stick out over the other
        const mine = (-sgn * m.lat - half(other, -sgn, m.s)) / 2;
        const extra = d < 14 ? Math.min(wide * (1 - smooth(d / 4)), mine - 0.02) : 0;
        if (d < 14) floor[i] = r3(own + extra);
        const room = Math.max(0.02, mine - extra);
        if (rocky && d > 14 && (m.s < 0 || m.s > other.length)) continue;
        const now = { soft: Math.min(p.own[key].soft * smooth(d / 14), room * 0.5) };
        now.rim = rocky ? Math.min(ROCK_REACH, room - now.soft) : Math.min(p.own[key].rim, room);
        now.lip = Math.max(rocky ? ROCK_HIGH : p.own[key].lip, 1.3 * (1 - smooth((d - 6) / 8))) * smooth((d - 0.6) / 4);
        // (from whichever end's wedge is nearer)
        for (const k of ['soft', 'rim', 'lip']) e[k] = e.past ? Math.min(e[k], now[k]) : now[k];
        e.past = 1;
        if (d < 8) e.fence = Math.max(e.fence, 9);
      }
    }
  }

  // The slip road runs onto a piece of the loop and ends at the same joint. Where the two
  // lie over each other the loop's floor is the floor, and the slip road carries on from it.
  function merge(slip, host, name, after) {
    const inside = (p, x, z, hint, more) => {
      const m = project(p, x, z, hint), k = val(m.lat > 0 ? p.half_right : p.half_left, m.s, p);
      return m.s >= -more && m.s <= p.length + 0.01 && Math.abs(m.lat) <= k + more;
    };
    const edgePoint = (p, i, sgn, more = 0) => { const q = p.at(i), l = sgn * ((sgn > 0 ? p.half_right : p.half_left)[i] + more); return [q.x - q.fz * l, q.z + q.fx * l]; };
    const back = (from, to, i) => clamp(to.length - (from.length - i * from.step), 0, to.length);
    let touch = slip.length, meet = host.length;
    for (let i = slip.n - 1; i >= 0; i--) {
      let any = false;
      for (let k = -8; k <= 8; k++) {
        const q = slip.at(i), l = k / 8 * ((k > 0 ? slip.half_right[i] : slip.half_left[i]) + 0.5);
        const m = project(host, q.x - q.fz * l, q.z + q.fx * l, back(slip, host, i));
        if (m.s >= -0.5 && Math.abs(m.lat) <= val(m.lat > 0 ? host.half_right : host.half_left, m.s, host) + 0.5) { any = true; meet = Math.min(meet, m.s); }
      }
      if (any) touch = i * slip.step;
    }
    meet = Math.max(0, meet);
    flatten(slip, 'to', slip.length - touch + 2); flatten(host, 'to', host.length - meet + 2);
    after.forEach(p => flatten(p, 'from', Math.min(2, p.length * 0.3)));
    // (an edge right on the other's edge counts as one of them, never both or neither)
    for (const [p, q, more] of [[slip, host, -0.02], [host, slip, 0.02]]) for (const [key, sgn] of [['left', -1], ['right', 1]]) {
      const open = p.heading.map((_, i) => i < p.n - 1 && inside(q, ...edgePoint(p, i, sgn), back(p, q, i), more));
      open[p.n - 1] = open[p.n - 2];
      for (let i = 0; i < p.n; i++) {
        if (open[i]) { Object.assign(p.E[key][i], { lip: 0, soft: 0, rim: 0, fence: 0, open: 1 }); continue; }
        let near = Infinity; open.forEach((o, k) => { if (o) near = Math.min(near, Math.abs(k - i) * p.step); });
        const e = p.E[key][i]; e.lip *= smooth((near - 1.2) / 6); e.rim *= smooth((near - 1.2) / 6); e.soft *= smooth(near / 8);
      }
    }
    let off = 0;
    for (let i = Math.round(touch / slip.step); i < slip.n; i++) { const q = slip.at(i), m = project(host, q.x, q.z, back(slip, host, i)); if (m.s > 0 && Math.abs(m.lat) < 8) off = Math.max(off, Math.abs(m.y - q.y)); }
    if (off > 0.6) bad(`${slip.id} is up to ${off.toFixed(2)} m above or below ${host.id} where they lie over each other`);
    aprons.push({ id: aprons.length, kind: 'slip', end: 'to', a: pieces.indexOf(host), b: pieces.indexOf(slip), side: 0, rows: [], whole: false, decide: [], nose: [r3(host.length - meet), r3(slip.length - touch)], apart: r3(off) });
  }

  // too short to rise into a shape and sink back out of it between two flat ends
  for (const p of track) if (p.length < 36 && p.flat[0] < 0.01 && p.flat[p.n - 1] < 0.01) p.flat.fill(0);

  // ---- one joint value for each thing, so nothing changes suddenly at a join
  const cut = p => p.S.map((S, i) => Object.fromEntries(SHAPE.map(k => [k, k === 'curve' ? S[k] : (S[k] + (k === 'tilt' ? -Math.tan(p.bank[i]) * smooth(Math.min(i, p.n - 1 - i) * p.step / BLEND) : 0)) * p.flat[i]])));
  for (const p of track) p.C = cut(p);
  const shapes = [], edges = [];
  names.forEach((name, j) => {
    const into = track.filter(p => p.to === j && p.lap), out = track.filter(p => p.from === j);
    if (into.length === 1 && out.length === 1) {
      const a = into[0], b = out[0], A = a.C[a.n - 1], B = b.C[0];
      const want = Object.fromEntries(SHAPE.map(k => [k, k === 'curve' ? (A[k] + B[k]) / 2 : Math.abs(A[k]) < 1e-6 || Math.abs(B[k]) < 1e-6 ? 0 : (A[k] + B[k]) / 2]));
      shapes.push([a, 'to', want], [b, 'from', want]);
    } else if (into.length + out.length) {
      const none = { tilt: 0, rise_left: 0, rise_right: 0 };
      into.forEach(p => shapes.push([p, 'to', none])); out.forEach(p => shapes.push([p, 'from', none]));
    }
    for (const [key, pick] of [['left', l => l[0]], ['right', l => l[l.length - 1]]]) {
      const a = pick(into.slice().sort((x, y) => x.to_offset - y.to_offset)), b = pick(out.slice().sort((x, y) => x.from_offset - y.from_offset));
      if (!a || !b) continue;
      const A = a.E[key][a.n - 1], B = b.E[key][0];
      const want = Object.fromEntries(PARTS.map(k => [k, A.open ? B[k] : (A[k] + B[k]) / 2]));
      edges.push([a, 'to', key, want], [b, 'from', key, want]);
      for (const slip of track.filter(p => p.to === j && !p.lap)) edges.push([slip, 'to', key, want]);
    }
  });
  const move = (p, end, want, blend, list, keys) => {
    const here = { ...list[at(p, end)] }, long = Math.min(blend, p.length / 2);
    for (let i = 0; i < p.n; i++) {
      const s = end === 'from' ? i * p.step : p.length - i * p.step, k = 1 - smooth(s / long);
      if (k > 0 && !list[i].open && !list[i].shared) for (const key of keys) list[i][key] += (want[key] - here[key]) * k;
    }
  };
  for (const [p, end, want] of shapes) move(p, end, want, BLEND, p.C, Object.keys(want));
  for (const [p, end, key, want] of edges) move(p, end, want, EDGE_BLEND, p.E[key], PARTS);

  // ---- written out
  for (const p of track) {
    p.shape = Object.fromEntries(SHAPE.map(k => [k, p.C.map(C => r5(C[k]))]));
    for (const key of ['left', 'right']) {
      p[`floor_${key}`] ||= p[`half_${key}`].slice();
      for (const part of PARTS) p[`${part}_${key}`] = p.E[key].map(e => r3(Math.max(0, e[part])));
      p[`open_${key}`] = p.E[key].some(e => e.open) ? p.E[key].map(e => e.open || 0) : [];
    }
    const steps = [], blocks = [];
    for (const o of p.obstacles) {
      if (o.kind === 'gap') steps.push([o.at * p.length, o.at * p.length + o.length, o.lat[0], o.lat[1], -o.depth, -o.depth]);
      else if (o.kind === 'step') {
        // up, then gently back down to the end of the piece, so its joint stays level
        const s = o.at * p.length, ramp = o.ramp || +(/([\d.]+) m long/.exec(o.safe?.how || '') || [])[1];
        // (or, right before a launch, it stays up: the flight starts from the ground there)
        const pad = p.next.every(k => pieces[k].type === 'launch');
        steps.push(pad ? [s, p.length + 2, -99, 99, o.height, o.height] : [s, p.length - 0.3, -99, 99, o.height, 0]);
        if (!pad && p.length - 0.3 - s < 2) bad(`${p.id}: only ${(p.length - s).toFixed(1)} m after its step to come back down to the joint`);
        if (ramp && o.safe?.lat) steps.push([s - ramp, s, o.safe.lat[0], o.safe.lat[1], 0, o.height]);
        else lack(p.id, "its step's ramp (safe.lat, and its length in safe.how)");
      } else if (typeof o.lat === 'number' && (o.radius || o.size)) {
        blocks.push({ kind: o.kind, surface: o.surface || 'ground', s: r3(o.at * p.length), lat: o.lat, radius: o.radius || Math.max(...[].concat(o.size)) / 2, height: o.height || 2 });
      } else lack(p.id, `its "${o.kind}" obstacle's lat and radius`);
    }
    const relief = [];
    for (const r of p.relief) {
      if (![r.at, r.length, r.width, r.height].every(x => typeof x === 'number')) { lack(p.id, `its "${r.kind}"'s at, length, width or height`); continue; }
      const s = r.at * p.length;
      relief.push([r3(s), r.lat || 0, r.length / 2, r.width / 2, r.height]);
      if (s < r.length / 2 || s + r.length / 2 > p.length) bad(`${p.id}: its ${r.kind} at ${r.at} runs past the end of the piece`);
    }
    Object.assign(p, { steps: steps.map(a => a.map(r3)), blocks, relief });
    for (const k of ['own', 'n', 'step', 'at', 'S', 'C', 'E', 'flat', 'obstacles', 'bank', 'profile', 'profile_numbers', 'bank_side', 'open_edge']) delete p[k];
  }
  return aprons;
}
