import { dirs, each, rect, index } from './math.js';

const isDeck = (c) => c?.ground === "ship's deck" && c.thing !== 'plank';
const edge = (x, z, d) =>
  [
    [x, z],
    [x + 1, z],
    [x + 1, z + 1],
    [x, z + 1],
  ][d].map((v) => v * 4);

function hull(w, cells, id) {
  // Chain the exposed grid edges clockwise. Chamfer only the outside
  // corners, leaving a 3 m landing even at a narrow bow.
  const edges = new Map(),
    rails = [];
  for (const i of cells) {
    const x = (i % w.w) + 1,
      z = Math.floor(i / w.w) + 1;
    for (const [d, [dx, dz]] of dirs.entries()) {
      const other = w.cells[index(w, x + dx, z + dz)];
      if (isDeck(other)) continue;
      const a = edge(x, z, d),
        b = edge(x, z, (d + 1) % 4);
      edges.set(a.join(), { a, b });
      if (other?.thing !== 'plank' && w.cells[i].thing !== 'cannon') {
        rails.push({
          id: 'rail',
          x: 4 * x + 2 + 2 * dx,
          y: w.decks[i],
          z: 4 * z + 2 + 2 * dz,
          yaw: (d * Math.PI) / 2,
          length: 4,
          height: 1,
          direction: d,
          open: 15,
          side: 'outer',
          cell: i,
        });
      }
    }
  }
  const loops = [];
  while (edges.size) {
    let e = edges.values().next().value;
    const points = [];
    while (e) {
      edges.delete(e.a.join());
      points.push(e.a);
      e = edges.get(e.b.join());
    }
    const line = [];
    for (let j = 0; j < points.length; j++) {
      const a = points[(j + points.length - 1) % points.length],
        b = points[j],
        c = points[(j + 1) % points.length];
      if (a[0] === c[0] || a[1] === c[1]) continue;
      for (const p of [a, c]) line.push([b[0] * 0.77 + p[0] * 0.23, b[1] * 0.77 + p[1] * 0.23]);
    }
    loops.push(line);
  }
  // For a hull with one span per station, fair the sheer through the
  // wider of each pair of rows. This preserves standing room at the bow.
  const rows = new Map();
  for (const i of cells) {
    const x = ((i % w.w) + 1) * 4,
      z = (Math.floor(i / w.w) + 1) * 4;
    const a = rows.get(z) ?? { z, l: x, r: x + 4, n: 0, y: 1.2 };
    a.l = Math.min(x, a.l);
    a.r = Math.max(x + 4, a.r);
    a.n++;
    a.y = Math.max(a.y, w.decks[i]);
    rows.set(z, a);
  }
  const ordered = [...rows.values()].sort((a, b) => a.z - b.z);
  const stations = [];
  if (ordered.every((a) => a.r - a.l === a.n * 4)) {
    for (let j = 0; j <= ordered.length; j++) {
      const a = ordered[Math.max(0, j - 1)],
        b = ordered[Math.min(j, ordered.length - 1)];
      stations.push({ z: ordered[0].z + j * 4, l: Math.min(a.l, b.l), r: Math.max(a.r, b.r) });
    }
    for (let j = 1; j < stations.length - 1; j++) {
      const a = stations[j - 1],
        b = stations[j],
        c = stations[j + 1];
      b.l = Math.min(b.l, (a.l + 2 * b.l + c.l) / 4);
      b.r = Math.max(b.r, (a.r + 2 * b.r + c.r) / 4);
    }
    loops[0] = [...stations.map((a) => [a.r, a.z]), ...stations.map((a) => [a.l, a.z]).reverse()];
    for (const o of rails) {
      if (!(o.direction % 2)) continue;
      const j = Math.floor((o.z - stations[0].z) / 4);
      const key = o.direction === 1 ? 'r' : 'l';
      const a = stations[j][key],
        b = stations[j + 1][key];
      o.x = (a + b) / 2;
      o.yaw = Math.atan2(-4, b - a);
      o.length = Math.hypot(4, b - a);
    }
    for (let j = rails.length - 1; j >= 0; j--) {
      const o = rails[j];
      if (!(o.direction % 2) && o.z > stations[0].z && o.z < stations.at(-1).z) rails.splice(j, 1);
    }
  }
  // Broad upper strake, turn of the bilge, then a narrow keel. Preserve
  // identical vertex counts between rings for indexed lofting.
  const sections = loops.map((loop) => {
    const cx = loop.reduce((s, p) => s + p[0], 0) / loop.length;
    const cz = loop.reduce((s, p) => s + p[1], 0) / loop.length;
    return [
      [1.2, 1, 1],
      [-1.15, 0.97, 0.98],
      [-3.4, 0.78, 0.93],
      [-4.8, 0.12, 0.84],
    ].map(([y, sx, sz]) => loop.map(([x, z]) => [cx + (x - cx) * sx, y, cz + (z - cz) * sz]));
  });
  return { id, cells, loops, stations, sections, rails, keel: -4.8, gunwale: 1.2 };
}

export function fleet(w) {
  const ships = [],
    seen = new Uint8Array(w.cells.length);
  w.decks = new Float32Array(w.cells.length);
  each(w, rect(w), (c, x, z, i) => {
    if (c.thing === 'plank') w.decks[i] = 1.2;
    if (!isDeck(c) || seen[i]) return;
    const cells = [i],
      fore = [],
      aft = [];
    seen[i] = 1;
    for (let k = 0; k < cells.length; k++) {
      const j = cells[k],
        a = (j % w.w) + 1,
        b = Math.floor(j / w.w) + 1;
      const t = w.cells[j];
      if (t.rise && t.thing === 'bulkhead') {
        const rows = t.rise === 'north' ? fore : aft;
        rows.push(b);
      }
      for (const [dx, dz] of dirs) {
        const q = index(w, a + dx, b + dz);
        if (!seen[q] && isDeck(w.cells[q])) {
          seen[q] = 1;
          cells.push(q);
        }
      }
    }
    const north = Math.max(...fore),
      south = Math.min(...aft);
    for (const j of cells) {
      const b = Math.floor(j / w.w) + 1;
      w.decks[j] = b < north || b > south ? 3.2 : 1.2;
      if (w.cells[j].thing === 'stairs') w.decks[j] += 1;
    }
    ships.push(hull(w, cells, ships.length));
  });
  return ships;
}
