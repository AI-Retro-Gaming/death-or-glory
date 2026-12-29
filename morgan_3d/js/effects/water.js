import { spray, foam, ring, smoke } from './particles.js';
import { Surge } from './surge.js';
import { wet } from './traces.js';
import { rand, spread } from './bursts.js';

const froth = [0.86, 0.94, 0.98],
  aqua = [0.29, 0.59, 0.64],
  mist = [0.65, 0.8, 0.84];
const key = (x, z) => Math.round(z / 4 - 0.5) * 65536 + Math.round(x / 4 - 0.5);
const neighbors = [1, -1, 65536, -65536];
const xs = [1, -1, 0, 0],
  zs = [0, 0, 1, -1];

export function splash(e, x, y, z, count, power, t = 0, ripple = true) {
  for (let i = 0; i < count; i++) {
    const a = rand(6.283),
      s = (0.52 + rand(2.6)) * power,
      v = (1.37 + rand(3.6)) * power;
    const u = Math.sin(a),
      w = Math.cos(a),
      r = (0.035 + rand(0.14)) * power;
    e.emit(
      spray,
      x + u * 0.17,
      y + 0.04,
      z + w * 0.17,
      t,
      Math.min(1.4, 0.18 * v),
      r,
      r * 0.51,
      froth,
      0.84,
      0.08,
      s * u,
      v,
      s * w,
      0.46,
      -9.8,
    );
  }
  if (!ripple) return;
  e.emit(ring, x, y + 0.064, z, t, 1.16, 0.26, 2.36 * power, mist, 0.55, 0.34);
  e.emit(foam, x, y + 0.056, z, t, 0.83, 0.42, 1.59 * power, froth, 0.63, 0);
}

// Snapshot before the host mutates the generator's cell records in place.
export function shoreline(cells, width) {
  const set = new Set();
  if (!cells) return set;
  for (let i = 0; i < cells.length; i++) {
    const c = cells[i];
    if (c?.wet || c?.water === true || c === 'water' || c?.ground === 'water') {
      if (Number.isFinite(c.x + c.z)) set.add(key(c.x, c.z));
      else if (width) set.add((1 + Math.floor(i / width)) * 65536 + 1 + (i % width));
    }
  }
  return set;
}

function front(e, c, t, u, v, rising, detail) {
  const y = Number.isFinite(c.ground) ? c.ground : c.y;
  const h = Math.max(e.water, y, c.y) + 0.08;
  const speed = rising ? 8 : 6;
  e.mark(wet, c.x, y, c.z, t + 0.12, rising ? 3.6 : 8.6, 3.25);
  for (let i = 0; i < detail; i++) {
    const lane = spread(2.24),
      back = 2 + spread(0.68);
    const x = c.x - u * back - v * lane,
      z = c.z - v * back + u * lane;
    const at = t + rand(0.114),
      s = speed * (0.87 + rand(0.32));
    const r = 0.65 + rand(0.62);
    e.emit(
      foam,
      x,
      h,
      z,
      at,
      0.86,
      r * 0.7,
      r * 1.38,
      i % 3 ? froth : aqua,
      0.61,
      0.03,
      u * s,
      0,
      v * s,
      1.04,
      0,
      spread(0.55),
    );
    e.emit(spray, x, h, z, at, 0.68, 0.39, 0.61, froth, 0.78, 0.06, u * s, rising ? 2.5 : 1.4, v * s, 0.95, -7.3);
    if (i % 2 === 0)
      e.emit(smoke, x, h + 0.1, z, at + 0.12, 1.5, 0.41, 1.31, mist, 0.21, 0, u * 3.1, 0.62, v * 3.1, 1.46);
    if (i % 3 === 0) splash(e, x + u * 2, h, z + v * 2, 5, rising ? 0.95 : 0.58, at + 0.23, false);
  }
}

/** How far a cell is from the nearest edge of the map, and the way in from there. */
function inward(id, { w, h }) {
  const x = id % 65536,
    z = Math.floor(id / 65536);
  const sides = [
    { gap: h - z, u: 0, v: -1 },
    { gap: z - 1, u: 0, v: 1 },
    { gap: x - 1, u: 1, v: 0 },
    { gap: w - x, u: -1, v: 0 },
  ];
  return sides.reduce((a, b) => (b.gap < a.gap ? b : a));
}

export function flood(e, changes, stage) {
  const batch = new Map();
  for (const c of changes) {
    if (c.from !== c.to) batch.set(key(c.x, c.z), { c, rising: c.to === 'water' });
  }
  const queue = [];
  for (const [id, node] of batch) {
    for (let i = 0; i < 4; i++) {
      const near = id + neighbors[i];
      if (!batch.has(near) && e.wet.has(near)) {
        Object.assign(node, { id, step: 0, u: -xs[i], v: -zs[i] });
        queue.push(node);
        break;
      }
    }
  }
  // Without water beside it a flood comes in from the nearest edge of the map.
  if (!queue.length && batch.size && stage.world) {
    const ways = [...batch].map(([id, node]) => ({ id, node, ...inward(id, stage.world) }));
    const least = Math.min(...ways.map((way) => way.gap));
    for (const { id, node, gap, u, v } of ways) {
      if (gap === least) queue.push(Object.assign(node, { id, step: 0, u, v }));
    }
  }
  // Flood fill each connected component, including isolated pools.
  let head = 0,
    max = 0;
  function spreadFront() {
    while (head < queue.length) {
      const n = queue[head++];
      for (let i = 0; i < 4; i++) {
        const other = n.id + neighbors[i],
          next = batch.get(other);
        if (!next || next.step !== undefined || next.rising !== n.rising) continue;
        Object.assign(next, { id: other, step: n.step + 1, u: xs[i], v: zs[i] });
        max = Math.max(max, next.step);
        queue.push(next);
      }
    }
  }
  spreadFront();
  for (const [id, node] of batch) {
    if (node.step !== undefined) continue;
    Object.assign(node, { id, step: 0, u: 0, v: 1 });
    queue.push(node);
    spreadFront();
  }
  const delay = Math.min(0.37, 3.2 / Math.max(1, max));
  e.surge?.dispose();
  e.surge = new Surge(stage, e.time, max * delay, (x, z) => e.wet.has(key(x, z)));
  for (const n of queue) {
    const dir = n.rising ? 1 : -1;
    const t = (n.rising ? n.step : max - n.step) * delay;
    e.surge.add(n.c.x, n.c.z, t, n.u * dir, n.v * dir);
    front(e, n.c, t, n.u * dir, n.v * dir, n.rising, queue.length > 92 ? 7 : 12);
    if (n.rising) e.wet.add(n.id);
    else e.wet.delete(n.id);
  }
  return max * delay + 1.75;
}
