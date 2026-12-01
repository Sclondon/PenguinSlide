// Part of make_courses.mjs: the small jumps, smooth bumps in the ground itself.
// A plan can place them: jumps: [{at, lat, width, length, height}] on a piece (its edge's share
// of the length, its middle, its flat width, how long it rises for, all in metres). On a course
// with none, this picks up to three, on the straightest flat stretches. (Claude's picks, for
// a first pass.) Every one leaves room to go round.
const DOWN = 3, SIDE = 2, PICK = 3;

export function jumps(pieces, lack) {
  const on = pieces.filter(p => p.lap && p.type !== 'launch');
  const write = (p, s, lat, width, length, height) => (p.small ||= []).push([s, lat, width / 2, length, DOWN, height, SIDE].map(x => Math.round(x * 1000) / 1000));
  for (const p of on) for (const j of p.jumps) write(p, j.at * p.length, j.lat || 0, j.width, j.length || 6, j.height || 0.5);
  if (!on.some(p => p.small)) {
    const found = [];
    for (const p of on) {
      if (p.type !== 'slide' || p.waves || p.patches.length || p.roof.length) continue;
      const n = p.heading.length, step = p.length / (n - 1), after = p.next.map(k => pieces[k]), before = pieces.filter(q => q.next.includes(pieces.indexOf(p)));
      // well away from launches, hills, splits, joins and walking
      const from = Math.max(...before.map(q => (q.type === 'launch' ? 24 : q.waves ? 30 : q.next.length > 1 || !q.lap ? 26 : 12)), p.split >= 0 ? 26 : 12, 12);
      const to = p.length - Math.max(after.length > 1 || p.split >= 0 ? 28 : 10, ...after.map(q => (q.type === 'launch' ? 30 : q.waves || q.type === 'walk' ? 26 : 10)));
      for (let i = Math.ceil(from / step); i * step <= to && i < n; i++) {
        let bad = 0, half = Infinity;
        for (let k = Math.max(0, Math.round(i - 10 / step)); k <= Math.min(n - 1, Math.round(i + 10 / step)); k++) {
          bad = Math.max(bad, Math.abs(p.bend[k]) * 60 + Math.abs(p.shape.rise_left[k]) + Math.abs(p.shape.rise_right[k]));
          half = Math.min(half, p.half_left[k], p.half_right[k]);
        }
        const s = i * step;
        if (half >= 4.5 && !p.steps.some(b => s > b[0] - 16 && s < b[1] + 16) && !p.blocks.some(b => Math.abs(b.s - s) < 16) && !p.relief.some(r => Math.abs(r[0] - s) < r[2] + 10)) found.push({ p, s, bad, half });
      }
    }
    found.sort((a, b) => a.bad - b.bad);
    const picked = [];
    for (const j of found) if (picked.length < PICK && !picked.some(q => q.p === j.p)) picked.push(j);
    for (const j of found) if (picked.length < 2 && !picked.some(q => q.p === j.p && Math.abs(q.s - j.s) < 30)) picked.push(j);
    picked.forEach((j, k) => write(j.p, j.s, k % 2 ? -j.half * 0.25 : j.half * 0.25, Math.max(3, j.half * 0.7), 6, [0.5, 0.4, 0.6][k]));
    if (picked.length < 2) lack('course', `only ${picked.length} small jumps fit`);
  }
  for (const p of pieces) { if (p.type !== 'launch') p.small ||= []; delete p.jumps; }
}
