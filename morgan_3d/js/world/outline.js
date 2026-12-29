import { clamp, cell, each, rect } from './math.js';

// The rule border is itself stored inside many playable arrays. Sample
// through it for relief only. Keep the original entries for adjudication.
export function bounds(w) {
  const r = rect(w);
  if (cell(w, 1, 1).thing !== 'boundary') return r;
  let right = 0,
    bottom = 0;
  each(w, r, (c, x, z) => {
    if (c.thing === 'boundary') {
      right = Math.max(right, x);
      bottom = Math.max(bottom, z);
    }
  });
  return right > 2 && bottom > 2 ? [2, 2, right, bottom] : r;
}

function distance(f, n) {
  // A truncated chamfer transform. No global flood fill is needed for edits.
  const d = new Float32Array(f.length);
  for (let i = 0; i < f.length; i++) {
    const sign = f[i] > 0.45;
    d[i] =
      (i % n && sign !== f[i - 1] > 0.45) ||
      (i >= n && sign !== f[i - n] > 0.45) ||
      (i % n < n - 1 && sign !== f[i + 1] > 0.45) ||
      (i + n < f.length && sign !== f[i + n] > 0.45)
        ? 0.25
        : 10;
  }
  for (let s of [1, -1]) {
    for (let i = s > 0 ? 0 : f.length - 1; i >= 0 && i < f.length; i += s) {
      const k = i - s * n,
        x = i % n;
      let a = d[i];
      if (x - s >= 0 && x - s < n) a = Math.min(a, d[i - s] + 0.5);
      if (k >= 0 && k < d.length) {
        a = Math.min(a, d[k] + 0.5);
        if (x) a = Math.min(a, d[k - 1] + 0.7071);
        if (x < n - 1) a = Math.min(a, d[k + 1] + 0.7071);
      }
      d[i] = a;
    }
  }
  for (let i = 0; i < f.length; i++) f[i] = f[i] > 0.45 ? -d[i] : d[i];
}

// Fixed support also makes a filtered subrectangle numerically identical
// to the corresponding full-map samples.
function blur(f, tmp, n, r) {
  for (let i = 0; i < f.length; i++) {
    let sum = 0;
    const x = i % n,
      a = Math.max(-r, -x),
      b = Math.min(r, n - 1 - x);
    for (let k = a; k <= b; k++) sum += f[i + k];
    tmp[i] = sum / (b - a + 1);
  }
  for (let i = 0; i < f.length; i++) {
    let sum = 0,
      count = 0;
    for (let j = Math.max(i - r * n, i % n); j <= i + r * n && j < f.length; j += n) {
      sum += tmp[j];
      count++;
    }
    f[i] = sum / count;
  }
}

export const fields = [
  'water',
  'pave',
  'path',
  'forest',
  'sand',
  'dry',
  'bog',
  'hill',
  'pasture',
  'void',
  'shallow',
  'hard',
  'tone',
  'ash',
];
const radii = [2, 2, 1, 2, 2, 2, 2, 3, 2, 1, 2, 2, 2, 2];

export function outline(w, r) {
  const [l, t, right, bottom] = r,
    n = (right - l) * 8,
    size = n * (bottom - t) * 8;
  const a = fields.map(() => new Float32Array(size));
  const [water, pave, path, forest, sand, dry, bog, hill, pen, rock, shallows, hard, tone, ash] = a;
  const [x0, z0, x1, z1] = w.bounds;
  const active = new Uint8Array(a.length);
  for (let z = t; z < bottom; z++)
    for (let x = l; x < right; x++) {
      const c = cell(w, clamp(x, x0, x1 - 1), clamp(z, z0, z1 - 1));
      const g = c.ground,
        art = c.p,
        bridge = c.thing === 'bridge';
      const masonry = ['wall', 'gate', 'square tower', 'round tower', 'city house', 'stairs', 'column'].includes(
        c.thing,
      );
      const earth = g === 'dry earth',
        grass = g === 'grass',
        beach = g === 'sand';
      const woods = c.wood || c.tree;
      for (let v = 0; v < 8; v++)
        for (let u = 0; u < 8; u++) {
          const i = ((z - t) * 8 + v) * n + (x - l) * 8 + u,
            k = (v * 8 + u) * 3;
          const green = art ? art[k + 1] : 0,
            blue = art ? art[k] : +c.wet;
          const brown = art ? art[k + 2] : 1;
          water[i] =
            w.kind === 'ships' || bridge ? 1 : c.waterArt ? (c.thing === 'ship' || c.thing === 'reef' ? 1 : blue) : 0;
          // A blocked bank may depict only a sliver of river. Keep the centre
          // in the channel without displacing the rest of the painted shore.
          if (c.stream && blue > 0.1) water[i] = 1;
          if (c.wet && !c.walk && (u - 3.5) ** 2 + (v - 3.5) ** 2 < 11) water[i] = 1;
          pave[i] = c.paved ? (masonry ? 1 : 1 - green) : 0;
          path[i] = g === 'dirt path' ? 1 - green : 0;
          forest[i] = woods ? 0.55 + 0.45 * green : 0;
          sand[i] = beach ? 1 - green : grass && w.kind === 'coast' ? brown : 0;
          dry[i] = earth ? 1 - green : grass ? brown * 0.75 : 0;
          bog[i] = g === 'swamp' ? 0.65 + 0.35 * green : 0;
          hill[i] =
            c.thing === 'volcano' ? 1 : c.thing === 'foothill' ? (w.kind === 'highland' ? 1 : 0.12 + 0.88 * brown) : 0;
          pen[i] = +!!c.pasture;
          rock[i] = +(g === 'nothing' && c.thing !== 'shaft');
          shallows[i] = +(c.wet && c.walk && !bridge);
          hard[i] = +(masonry || c.paved || bridge);
          tone[i] = +(!!c.tone || !!c.wadi);
          ash[i] = +(g === 'ash');
        }
    }
  const tmp = new Float32Array(size);
  for (let j = 0; j < a.length; j++) {
    const f = a[j];
    if (!f.some(Boolean)) {
      if (j < 2) f.fill(10);
      continue;
    }
    active[j] = 1;
    if (j < 2) distance(f, n);
    const raw = j === 0 ? f.slice() : null;
    blur(f, tmp, n, radii[j]);
    blur(f, tmp, n, radii[j]);
    // Keep narrow tributaries through the low-pass filter.
    if (raw) {
      for (let i = 0; i < size; i++) {
        if (raw[i] < 0) f[i] = Math.min(f[i], raw[i] * 0.8);
      }
    }
    if (j === 7 && w.kind === 'highland') {
      blur(f, tmp, n, 10);
      blur(f, tmp, n, 10);
    }
  }
  return { a, n, x: l * 4, z: t * 4, rows: size / n, active };
}

export function sample(f, x, z, out) {
  const u = clamp(2 * (x - f.x) - 0.5, 0, f.n - 1.001);
  const v = clamp(2 * (z - f.z) - 0.5, 0, f.rows - 1.001);
  const i = Math.floor(u),
    j = Math.floor(v),
    k = i + j * f.n;
  const tx = u - i,
    tz = v - j,
    b = k + f.n;
  for (let m = 0; m < f.a.length; m++) {
    if (!f.active[m]) {
      out[m] = m < 2 ? 10 : 0;
      continue;
    }
    const a = f.a[m];
    out[m] = (a[k] + (a[k + 1] - a[k]) * tx) * (1 - tz) + (a[b] + (a[b + 1] - a[b]) * tx) * tz;
  }
}
