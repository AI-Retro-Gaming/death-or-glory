import { cell, each, rect, index, dirs } from './math.js';

function matches(w, x, z, p) {
  if (p.test === 'east') return cell(w, x + 1, z)?.part?.group === p.group;
  const a = cell(w, x - p.x, z - p.y);
  return a?.part?.group === p.group && a.part.x === 0 && a.part.y === 0;
}

// Group by the origin encoded by each part, not by connected colour.
// This also preserves clipped fragments along the border.
export function groups(w) {
  const found = new Map(),
    seen = new Set();
  each(w, rect(w), (c, x, z, i) => {
    if (seen.has(i) || (!c.part && !c.cluster && !c.relief)) return;
    let p = c.variant && matches(w, x, z, c.variant) ? c.variant : c.part;
    // A common cap crowns either a small feature or the centre of a wide one.
    const base = c.alternateBase && cell(w, x, z + 1)?.part;
    if (base && base.group === c.alternateBase && (base.y === 0 || base.group === 'pine peak')) {
      p = { group: base.group, x: base.x, y: base.y - 1 };
    }
    const id = c.thing;
    const key = p ? [p.group, x - p.x, z - p.y].join('/') : String(i);
    let g = found.get(key);
    if (!g) {
      g = { id, key, cells: [], l: x, t: z, r: x, b: z, group: p?.group };
      found.set(key, g);
    }
    if (c.relief) g.id = id;
    const queue = [[x, z]];
    seen.add(i);
    for (let k = 0; k < queue.length; k++) {
      const [a, b] = queue[k];
      g.l = Math.min(g.l, a);
      g.r = Math.max(g.r, a);
      g.t = Math.min(g.t, b);
      g.b = Math.max(g.b, b);
      g.cells.push(index(w, a, b));
      if (!c.cluster) continue;
      for (const [dx, dz] of dirs) {
        const u = a + dx,
          v = b + dz,
          j = index(w, u, v);
        if (seen.has(j) || cell(w, u, v)?.cluster !== c.cluster) continue;
        seen.add(j);
        queue.push([u, v]);
      }
    }
  });
  const all = [...found.values()];
  for (const g of all) {
    g.x = (g.l + g.r + 1) * 2;
    g.z = (g.t + g.b + 1) * 2;
    g.w = (g.r - g.l + 1) * 4;
    g.d = (g.b - g.t + 1) * 4;
  }
  return all;
}

// A curved perimeter is one assembly with an open, furnished middle.
export function bastions(w) {
  const out = new Map();
  each(w, rect(w), (c, x, z, i) => {
    if (!c.bastion) return;
    const { x: u, y: v, w: width, d } = c.bastion;
    const a = x - u,
      b = z - v,
      key = a + ',' + b;
    if (!out.has(key))
      out.set(key, {
        id: 'round bastion',
        x: 4 * a + 2 * width,
        z: 4 * b + 2 * d,
        y: 0,
        w: width * 4,
        d: d * 4,
        height: 3.5,
        cells: [],
      });
    out.get(key).cells.push(i);
  });
  return [...out.values()];
}
