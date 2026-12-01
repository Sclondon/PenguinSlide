// Part of make_courses.mjs: the minimap's lines. The steps and numbers are the planner's, from
// miniLine() and mini() in art/courses/draw_maps.mjs. (That file can't be imported: it redraws
// its pictures when it loads. If its recipe changes, change this to match.)
//   1. fit the course in the box, turned a quarter if it's wide
//   2. inside each split, push the ways apart until they can be told apart
//   3. where lines cross, leave a real gap in the lower one
export const MINI = { w: 110, h: 150, pad: 9, line: 4, edge: 1.5, apart: 11.5 };

const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const r2 = x => Math.round(x * 100) / 100;
const span = (list, a) => [Math.min(...list.map(q => q[a])), Math.max(...list.map(q => q[a]))];

function lines(c) {
  const tracks = c.pieces.filter(p => p.type !== 'launch' && !p.once);
  const P = tracks.flatMap(p => p.line.map(o => [o.pos[0], o.pos[2]])), [x0, x1] = span(P, 0), [z0, z1] = span(P, 1);
  const turned = x1 - x0 > (z1 - z0) * 1.25, size = turned ? [z1 - z0, x1 - x0] : [x1 - x0, z1 - z0];
  const place = p => { const q = [p[0] - (x0 + x1) / 2, p[2] - (z0 + z1) / 2]; return turned ? [-q[1], q[0]] : q; };
  const room = [MINI.w - 2 * MINI.pad, MINI.h - 2 * MINI.pad];
  let k = Math.min(room[0] / size[0], room[1] / size[1]), out, height;
  for (let round = 0; round < 12; round++) {
    const pts = Object.fromEntries(c.pieces.map(p => [p.id, p.line.map(o => place(o.pos).map(v => v * k))]));
    for (const sp of c.splits || []) {
      const ways = sp.ways.map(w => w.pieces.flatMap(id => pts[id].map((q, i) => ({ id, i, q })))), N = 60;
      const pick = (w, u) => w[Math.round(u * (w.length - 1))].q, mid = [], gaps = [];
      for (let n = 0; n <= N; n++) { const qs = ways.map(w => pick(w, n / N)); mid.push([0, 1].map(a => { const [lo, hi] = span(qs, a); return (lo + hi) / 2; })); }
      for (const u of [0.35, 0.5, 0.65]) for (let i = 0; i < ways.length; i++) for (let j = i + 1; j < ways.length; j++) {
        const at = pick(ways[i], u);
        gaps.push(Math.min(...ways[j].filter((_, t) => t % 2 === 0).map(z => Math.hypot(z.q[0] - at[0], z.q[1] - at[1]))));
      }
      const near = gaps.sort((a, b) => a - b)[Math.floor(gaps.length / 3)], F = clamp(MINI.apart / Math.max(near, 1), 1, 2.6);
      for (const w of ways) w.forEach((z, n) => {
        const u = n / (w.length - 1), m = mid[Math.round(u * N)], f = 1 + (F - 1) * Math.min(1, 4 * u, 4 * (1 - u));
        pts[z.id][z.i] = [m[0] + (z.q[0] - m[0]) * f, m[1] + (z.q[1] - m[1]) * f];
      });
      // every way starts and ends exactly on its joint, so the lines meet
      for (const w of ways) {
        const J = [sp.from, sp.to].map(j => place(c.joints[j].pos).map(v => v * k)), ends = [w[0], w[w.length - 1]].map(z => pts[z.id][z.i].slice());
        w.forEach((z, n) => {
          const u = n / (w.length - 1), f = [1 - u / 0.2, 1 - (1 - u) / 0.2].map(x => { x = Math.max(0, x); return x * x * (3 - 2 * x); });
          for (const a of [0, 1]) for (const e of [0, 1]) pts[z.id][z.i][a] += (J[e][a] - ends[e][a]) * f[e];
        });
      }
    }
    const all = tracks.flatMap(p => pts[p.id]), [xa, xb] = span(all, 0), [ya, yb] = span(all, 1);
    const over = Math.max((xb - xa) / room[0], (yb - ya) / room[1]);
    height = Math.min(MINI.h, yb - ya + 2 * MINI.pad);
    out = Object.fromEntries(Object.entries(pts).map(([id, list]) => [id, list.map(q => [q[0] - (xa + xb) / 2 + MINI.w / 2, q[1] - (ya + yb) / 2 + height / 2])]));
    if (over <= 1.001 && over > 0.985) break;
    k /= over;
  }
  return { pts: out, height: Math.ceil(height), turned };
}

// Where each lower line passes under an upper one: [piece, from sample, to sample] to leave out
function gaps(c, pts) {
  const tracks = c.pieces.filter(p => p.type !== 'launch' && !p.once), found = [];
  const wide = MINI.line / 2 + MINI.edge + 0.8;
  const meet = (p, q, r, t) => {
    const d = (q[0] - p[0]) * (t[1] - r[1]) - (q[1] - p[1]) * (t[0] - r[0]);
    if (Math.abs(d) < 1e-9) return false;
    const u = ((r[0] - p[0]) * (t[1] - r[1]) - (r[1] - p[1]) * (t[0] - r[0])) / d, v = ((r[0] - p[0]) * (q[1] - p[1]) - (r[1] - p[1]) * (q[0] - p[0])) / d;
    return u >= 0 && u <= 1 && v >= 0 && v <= 1;
  };
  for (const p of tracks) for (const q of tracks) {
    if (p === q) continue;
    const A = pts[p.id], B = pts[q.id];
    for (let i = 0; i + 2 < A.length; i += 2) for (let j = 0; j + 2 < B.length; j += 2) {
      // (ways meet at their joints without crossing: those aren't 3 m apart in height)
      if (q.line[j].pos[1] - p.line[i].pos[1] < 3 || !meet(A[i], A[i + 2], B[j], B[j + 2])) continue;
      let from = i, to = i + 2;
      const clear = k => Math.min(...B.slice(Math.max(0, j - 30), j + 33).map(z => Math.hypot(z[0] - A[k][0], z[1] - A[k][1]))) > wide;
      while (from > 0 && !clear(from)) from--;
      while (to < A.length - 1 && !clear(to)) to++;
      // lines that cross at a shallow angle can touch several times: one gap for them all
      const last = found.find(g => g[0] === p.id && from <= g[2] + 2 && to >= g[1] - 2);
      if (last) { last[1] = Math.min(last[1], from); last[2] = Math.max(last[2], to); } else found.push([p.id, from, to]);
    }
  }
  return found;
}

// Added to each piece as `mini` (x, y, x, y... in pixels, one for each sample), and returned:
// {width, height, gaps: [[piece, from, to (metres)]], launches: [[x, y]], lap: [x, y, dx, dy]}
export function minimap(c, pieces, order) {
  const { pts, height, turned } = lines(c);
  for (const p of pieces) p.mini = pts[p.id].flatMap(q => q.map(r2));
  const metres = (id, i) => { const p = c.byId[id]; return r2(p.length * i / (p.line.length - 1)); };
  const first = pts[pieces.find(p => p.lap && p.progress[0] === 0)?.id] || pts[c.pieces[0].id];
  const along = [first[Math.min(3, first.length - 1)][0] - first[0][0], first[Math.min(3, first.length - 1)][1] - first[0][1]], l = Math.hypot(...along) || 1;
  return {
    width: MINI.w, height, turned, line: MINI.line, edge: MINI.edge,
    gaps: gaps(c, pts).map(([id, a, b]) => [order[id], metres(id, a), metres(id, b)]),
    launches: c.pieces.filter(p => p.type === 'launch').map(p => pts[p.id][0].map(r2)),
    lap: [...first[0].map(r2), r2(along[0] / l), r2(along[1] / l)],
  };
}
