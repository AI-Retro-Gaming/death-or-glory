import { hash, heightAt, clamp, inside } from './math.js';

// Keep a clear disc around every cell centre, including the neighbours.
export function scatter(w, c, x, z, i, trees, stones) {
  const seed = w.seed,
    cx = x * 4 + 2,
    cz = z * 4 + 2;
  const random = (k) => hash(x, z, seed + k);
  const offset = (k) => {
    const a = random(k) * Math.PI * 2;
    const d = 1.65 + 0.16 * random(k + 1);
    return [cx + d * Math.cos(a), cz + d * Math.sin(a)];
  };
  if (c.wood || c.tree) {
    const [u, v] = offset(50),
      kind = c.tree ? c.thing : 'fir';
    const h = kind === 'fir' ? 7.2 + 4 * random(52) : 6.1 + 3 * random(52);
    trees.push(tree(w, u, v, h, kind, i, true));
    if (c.wood && random(53) > 0.53) {
      trees.push(tree(w, 2 * cx - u, 2 * cz - v, 3.2 + 2.6 * random(54), 'fir', i, true));
    }
  }
  if (c.thing === 'stones') {
    const [u, v] = offset(60);
    stones.push(stone(w, u, v, 0.55 + 0.11 * random(64), i));
    stones.push(stone(w, 2 * cx - u, 2 * cz - v, 0.4, i));
  }
  if (w.closed || w.kind === 'ships' || c.thing || w.climate === 'arid') return;
  const { width, data } = w.masks.mask1;
  for (let j = 0; j < 24; j++) {
    const u = cx - 2 + 4 * random(70 + 2 * j),
      v = cz - 2 + 4 * random(71 + 2 * j);
    const k = Math.floor((v - w.mask[1]) * 4) * width + Math.floor((u - w.mask[0]) * 4);
    const d = (data[k * 3] / 255) * 8 - 4,
      size = 0.14 + 0.42 * random(120 + j);
    if (Math.abs(d) > 0.74 || data[k * 3 + 1] < 157 || Math.hypot(u - cx, v - cz) < 1.31 + size / 2) continue;
    if (random(150 + j) < 0.65 - Math.abs(d) * 0.7) stones.push(stone(w, u, v, size, i));
  }
}

function stone(w, x, z, size, i) {
  const s = w.seed,
    u = Math.floor(x * 10),
    v = Math.floor(z * 10);
  return {
    x,
    y: heightAt(w, x, z) + 0.12 * size,
    z,
    size,
    yaw: hash(u, v, s) * 6.28,
    tilt: hash(u, v, s + 1) * 0.5 - 0.25,
    flat: 0.5 + hash(u, v, s + 2) * 0.3,
    kind: Math.floor(hash(u, v, s + 3) * 4),
    cell: i,
  };
}

function tree(w, x, z, height, kind, i, near) {
  const variant = hash(Math.floor(x), Math.floor(z), w.seed + 1);
  const type =
    kind === 'fir' ? (height < 6 ? 5 : Math.floor(variant * 3)) : kind === 'palm' ? 6 : 3 + Math.floor(variant * 2);
  return {
    x,
    y: heightAt(w, x, z),
    z,
    height,
    yaw: variant * 6.283,
    kind,
    type,
    tint: hash(Math.floor(3 * x), Math.floor(3 * z), w.seed + 2),
    near,
    cell: i,
  };
}

export function woods(w) {
  if (w.closed || w.kind === 'ships' || w.climate === 'arid') return [];
  const out = [],
    far = w.masks.far,
    s = w.seed;
  const [l, t, r, b] = w.bounds.map((v) => v * 4);
  for (let a = -490; a < r + 490; a += 5)
    for (let q = -490; q < b + 490; q += 5) {
      const x = a + 4 * hash(a, q, s),
        z = q + 4 * hash(a, q, s + 1);
      if (inside([4, 4, (w.w + 1) * 4, (w.h + 1) * 4], x, z)) continue;
      const dist = Math.hypot(x - clamp(x, l, r), z - clamp(z, t, b));
      if (dist > 490) continue;
      const k = 3 * (Math.floor((x - w.far[0]) / 2) + far.width * Math.floor((z - w.far[1]) / 2));
      if (far.data[k] < 160 || far.data[k + 1] < 162 || 255 * hash(a, q, s + 2) > far.data[k + 2]) continue;
      const kind = hash(a, q, s + 3) > 0.23 ? 'fir' : w.climate === 'palm' ? 'palm' : 'broadleaf tree';
      out.push(tree(w, x, z, 6 + 6 * hash(a, q, s + 4), kind, -1, dist < 45));
    }
  return out;
}
