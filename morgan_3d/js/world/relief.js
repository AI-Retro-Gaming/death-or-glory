import { clamp, smooth, noise, mix, hash, ridge, each } from './math.js';
import { sample } from './outline.js';

// Sample the last real strip of terrain along a slowly bending continuation.
// Keep the continuation coherent between the near grid and the far textures.
export function terrainFields(w, f, x, z, a) {
  const [l, t, r, b] = w.bounds;
  const dx = x - clamp(x, 4 * l, 4 * r),
    dz = z - clamp(z, 4 * t, 4 * b);
  const out = Math.sqrt(dx * dx + dz * dz);
  const s = w.seed;
  let u = x,
    v = z;
  if (out && !w.closed) {
    const bend = Math.min(75, out * 0.35);
    u += bend * noise(z, dz, 85, s + 1);
    v += bend * noise(x, dx, 92, s + 9);
    // Do not extend one corner sample over a whole quadrant.
    if (dx && dz) {
      const arc = Math.min(Math.abs(dx), Math.abs(dz));
      if (Math.abs(dx) > Math.abs(dz)) {
        v = (dz > 0 ? 4 * b - arc * 0.24 : 4 * t + arc * 0.24) + bend * noise(x, z, 130, s + 1);
      } else {
        u = (dx > 0 ? 4 * r - arc * 0.24 : 4 * l + arc * 0.24) + bend * noise(x, z, 124, s);
      }
    }
    if (Math.abs(dx) > Math.abs(dz)) u = dx > 0 ? 4 * r : 4 * l;
    else v = dz > 0 ? 4 * b : 4 * t;
    u = clamp(u, 4 * l + 0.4, 4 * r - 0.4);
    v = clamp(v, 4 * t + 0.4, 4 * b - 0.4);
  }
  sample(f, u, v, a);
  if (w.closed) return 0;
  a[0] += (w.kind === 'desert' ? 0.8 : 0.24) * noise(x, z, 4.7, s + 2) + 0.09 * noise(x, z, 1.8, s + 3);
  a[1] += 0.18 * noise(x, z, 6, s + 4);
  if (w.kind === 'ships') {
    a[0] = -10;
    return out;
  }
  if (out) {
    const fade = smooth(3, 45, out);
    a[10] *= 1 - fade;
    a[8] *= 1 - fade;
    const wild = w.climate === 'arid' ? 0 : smooth(-0.38, 0.34, noise(x, z, 63, s + 5));
    a[3] = mix(a[3], wild, fade) * smooth(0.3, 3, a[0]) * smooth(0.5, 4, a[1]);
    if (w.kind === 'coast') {
      a[4] = mix(a[4], smooth(18, 2, a[0]), fade);
    }
  }
  return out;
}

/** So far from the paving a mountain is as high as it likes, metres. */
const FOOT = 5;

export function groundHeight(w, x, z, a, out) {
  const seed = w.seed,
    ws = a[0];
  const broad = noise(x, z, 19, seed + 6),
    micro = noise(x, z, 3.3, seed + 7);
  if (w.kind === 'dungeon') return 0;
  if (w.kind === 'cave') {
    return (
      0.23 * broad +
      0.075 * micro +
      smooth(0.045, 0.94, a[9] + 0.12 * micro) * (4.1 + 0.72 * micro + 1.4 * ridge(x, z, 5, seed + 8))
    );
  }
  if (w.kind === 'ships') return -10 + 1.7 * broad + 0.2 * micro;
  const desert = w.kind === 'desert',
    high = w.kind === 'highland';
  let y = 0.23 + broad * 0.39 + micro * 0.058 + 0.14 * noise(x, z, 8, seed + 9);
  if (desert) {
    const wind = x + z * 0.45 + 6 * broad + 1.8 * noise(x, z, 11, seed);
    y += 0.17 * Math.sin(wind * 0.54) + 0.7 * noise(x, z, 35, seed) - 0.82 * a[5];
  }
  if (a[7] > 0.001) {
    const ribs = ridge(x + broad, z, high ? 17 : 7, seed + 11);
    y += high ? a[7] * (8.8 + 1.5 * broad + 2.8 * ribs) : a[7] * (2.1 + 2.4 * ribs);
  }
  y *= (1 - 0.9 * a[6]) * (1 - 0.9 * a[11]) * (1 - 0.68 * a[2]);
  if (out > 2) {
    const far = smooth(18, 340, out),
      mountain = smooth(280, 980, out);
    const hills = noise(x, z, 147, seed + 15);
    let h = (16 + 17 * hills) * far + smooth(2, 80, out) * 3 * noise(x, z, 44, seed);
    h += mountain * (40 + 135 * ridge(x, z, 400, seed + 21));
    if (desert) h = 0.4 * h + 5 * smooth(3, 100, out) * ridge(x, z, 77, seed + 17);
    y += h * smooth(0, 9, ws) * smooth(-1, 8, a[1]) * (1 - a[2]);
  }
  const level = w.water.level;
  if (ws > 0) y = Math.max(y, level + 0.3);
  if (ws > 8) return y;
  if (ws <= 0) {
    const depth = Math.min(-ws * 0.41, 1.3 - ws * 0.22) * (w.water.kind === 'sea' ? 1.4 : 1);
    return level - mix(depth, Math.min(0.48, depth), a[10]) + 0.07 * micro * smooth(0, 1, -ws);
  }
  const beach = w.kind === 'coast' ? 0.95 : a[4];
  return mix(level, y, smooth(0, 2.65 + beach * 4 + 0.35 * broad, ws));
}

// Stamp only the affected discs. The shoulder is domain-warped and cut
// with multiscale ridges. A vent loses height inside its broken caldera.
// The foot of a mountain ends where streets, yards and walls are.
export function stamp(w, g, area, f) {
  const vent = g.id === 'volcano',
    dune = g.id === 'dune',
    pit = g.id === 'crater';
  if (!dune && !pit && !vent && g.id !== 'mountain') return;
  const s = w.seed + g.cells[0],
    size = Math.max(g.w, g.d);
  const radius = pit ? 5.5 : dune ? size * 0.72 : vent ? size * 0.44 : size * 0.77 + 2;
  const h = pit ? 1.5 : dune ? size * 0.21 : size * (0.91 + 0.28 * hash(g.x, g.z, s));
  const [x0, z0] = w.mask;
  const paving = (x, z) => {
    terrainFields(w, f, x, z, near);
    return near[1];
  };
  const near = new Float64Array(f.a.length);
  const left = Math.max(area[0], g.x - radius * 1.4),
    right = Math.min(area[2], g.x + radius * 1.4);
  const top = Math.max(area[1], g.z - radius * 1.4),
    bottom = Math.min(area[3], g.z + radius * 1.4);
  for (let z = Math.ceil(top * 2) / 2; z < bottom; z += 0.5) {
    for (let x = Math.ceil(left * 2) / 2; x < right; x += 0.5) {
      const i = 2 * (x - x0) + w.offset,
        j = 2 * (z - z0) + w.offset;
      const k = j * w.nx + i;
      const u = x - g.x,
        v = z - g.z;
      const warp = noise(x, z, radius * 0.55, s);
      const a = u / radius + 0.115 * warp;
      const b = (v / radius) * (dune ? 1.54 : 1) + 0.109 * noise(x, z, radius * 0.62, s + 1);
      const r = Math.sqrt(a * a + b * b);
      if (r >= 1) continue;
      const cuts = ridge(x + warp, z, radius * 0.68, s + 2);
      let f = (1 - r) ** 1.23 * (0.76 + cuts * 0.61);
      if (vent) f = (0.79 + 0.54 * cuts) * (1 - r) * (0.29 + 0.71 * smooth(0.04, 0.29, r));
      if (dune) f = smooth(1, 0.08, r) * (0.9 + 0.22 * a + 0.14 * warp);
      if (pit) f = -0.95 * smooth(0.62, 0.18, r) + 0.42 * Math.exp(-((r - 0.64) ** 2) * 52);
      const m = h * f;
      if (pit || dune) w.heights[k] += m;
      else if (vent) w.heights[k] += m * smooth(1, 0.55, r);
      else w.heights[k] = Math.max(w.heights[k], (m + 0.14 * w.heights[k]) * smooth(0, FOOT, paving(x, z)));
    }
  }
}

// Erode neighbouring walkable slopes together. Each sweep propagates at
// most half a metre so the dependency radius is bounded even after edits.
export function terraces(w, area, f) {
  if (w.kind !== 'highland') return;
  const pad = area === w.mask ? 0 : 17;
  const l = area[0] - pad,
    t = area[1] - pad;
  const n = (area[2] - l + pad) * 2,
    m = (area[3] - t + pad) * 2;
  const fields = new Float64Array(f.a.length);
  let a = new Float32Array(n * m),
    temp = new Float32Array(n * m);
  const open = new Float32Array(n * m);
  const start = w.offset + 2 * (l - w.mask[0]) + (w.offset + 2 * (t - w.mask[1])) * w.nx;
  for (let j = 0; j < m; j++) {
    const k = start + j * w.nx;
    a.set(w.heights.subarray(k, k + n), j * n);
  }
  for (let j = 0; j < m; j++)
    for (let i = 0; i < n; i++) {
      const x = l + i * 0.5,
        z = t + j * 0.5;
      if (pad && (x < area[0] || z < area[1] || x >= area[2] || z >= area[3])) {
        const out = terrainFields(w, f, x, z, fields);
        a[j * n + i] = groundHeight(w, x, z, fields, out);
      }
      open[j * n + i] = 0.172 + 0.047 * noise(x, z, 5, w.seed + 44);
    }
  for (let pass = 0; pass < 32; pass++) {
    temp.set(a);
    for (let k = n + 1; k < a.length - n - 1; k++) {
      if (k % n === 0 || k % n === n - 1) continue;
      const low = Math.min(a[k - 1], a[k + 1], a[k - n], a[k + n]);
      const diagonal = Math.min(a[k - n - 1], a[k - n + 1], a[k + n - 1], a[k + n + 1]);
      temp[k] = Math.min(a[k], low + open[k], diagonal + 1.4 * open[k]);
    }
    const swap = a;
    a = temp;
    temp = swap;
  }
  // Cut shallow gullies back into the upper slopes after the broad pass.
  for (let j = pad * 2; j < m - pad * 2; j++)
    for (let i = pad * 2; i < n - pad * 2; i++) {
      const h = a[j * n + i],
        x = l + i * 0.5,
        z = t + j * 0.5;
      const chisel = 0.78 * (ridge(x, z, 13, w.seed + 32) - 0.4) + 0.25 * noise(x, z, 7, w.seed);
      w.heights[start + j * w.nx + i] = h + smooth(1, 7, h) * chisel;
    }
}

// Bound both triangle derivatives across a 3 m landing. This leaves the
// remaining metre between landings for steps, banks and scarp faces.
export function landings(w, area) {
  const n = w.nx,
    a = w.heights,
    [x0, z0] = w.mask;
  const limit = 0.235;
  each(w, area, (c, x, z) => {
    const k = (w.offset + 8 * z + 4 - 2 * z0) * n + w.offset + 8 * x + 4 - 2 * x0;
    if (w.kind === 'dungeon' && c.thing === 'shaft') {
      for (let j = -4; j <= 4; j++) a.fill(-18, k + j * n - 4, k + j * n + 5);
      return;
    }
    if (w.kind === 'dungeon' || w.kind === 'ships') return;
    if (c.wet && !c.walk) {
      a[k] = Math.min(a[k], w.water.level - 0.55);
      return;
    }
    if (!c.walk || c.thing === 'bridge') return;
    if (c.wet && a[k] < w.water.level - 0.6) a[k] = w.water.level - 0.55;
    if (!c.wet && a[k] < w.water.level + 0.15) a[k] = w.water.level + 0.15;
    // Grow a Lipschitz patch from the centre. Intersect the bounds
    // imposed by the already-visited neighbours in each quadrant.
    for (let j of [0, 1, -1, 2, -2, 3, -3]) {
      for (let i of [0, 1, -1, 2, -2, 3, -3]) {
        if (!i && !j) continue;
        const p = k + j * n + i;
        const u = a[p - (i ? Math.sign(i) : n * Math.sign(j))];
        const v = a[p - (j ? n * Math.sign(j) : Math.sign(i))];
        a[p] = clamp(a[p], Math.max(u, v) - limit, Math.min(u, v) + limit);
      }
    }
  });
}
