export const clamp = (v, a = 0, b = 1) => (v < a ? a : v > b ? b : v);
export const mix = (a, b, t) => a + (b - a) * t;
const cubic = (t) => t * t * (3 - 2 * t);
export const smooth = (a, b, v) => cubic(clamp((v - a) / (b - a)));
export const byte = (v) => Math.round(255 * clamp(v));

// Address randomness by location so a distant edit never advances a stream.
export function hash(x, z, seed) {
  let n = Math.imul(x, 374761393) + Math.imul(z, 668265263) + Math.imul(seed, 1274126177);
  n = Math.imul(n ^ (n >>> 13), 1274126177);
  return ((n ^ (n >>> 16)) >>> 0) / 4294967296;
}

export function noise(x, z, scale, seed) {
  const a = (0.8 * x - 0.6 * z) / scale,
    b = (0.6 * x + 0.8 * z) / scale;
  const i = Math.floor(a),
    j = Math.floor(b),
    u = cubic(a - i),
    v = cubic(b - j);
  return (
    2 * mix(mix(hash(i, j, seed), hash(i + 1, j, seed), u), mix(hash(i, j + 1, seed), hash(i + 1, j + 1, seed), u), v) -
    1
  );
}

export function ridge(x, z, scale, seed) {
  let sum = 0;
  for (let i = 0; i < 4; i++, scale *= 0.5) {
    const a = 1 - Math.abs(noise(x, z, scale, seed + i));
    sum += (a * a) / (2 << i);
  }
  return sum;
}

export function axis(a, b, closed) {
  const side = [];
  if (!closed) {
    for (let r = 0, step = 0.5; r < 1250;) {
      r += step *= 1.075;
      side.push(r);
    }
  }
  const values = Array.from({ length: (b - a) * 2 + 1 }, (_, i) => a + i / 2);
  return Float32Array.from([...side.map((s) => a - s).reverse(), ...values, ...side.map((s) => b + s)]);
}

function find(a, x) {
  let lo = 0,
    hi = a.length - 2;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (x < a[mid]) hi = mid - 1;
    else lo = mid;
  }
  return lo;
}

export function heightAt({ xs, zs, heights: h }, x, z) {
  const i = find(xs, x),
    j = find(zs, z),
    n = xs.length,
    k = i + j * n;
  const u = clamp((x - xs[i]) / (xs[i + 1] - xs[i]));
  const v = clamp((z - zs[j]) / (zs[j + 1] - zs[j]));
  return mix(mix(h[k], h[k + 1], u), mix(h[k + n], h[k + n + 1], u), v);
}

export const dirs = [
  [0, -1],
  [1, 0],
  [0, 1],
  [-1, 0],
];
export const inside = (r, x, z) => x >= r[0] && x < r[2] && z >= r[1] && z < r[3];
export const expand = (r, n) => [r[0] - n, r[1] - n, r[2] + n, r[3] + n];
export const clip = (a, b) => [Math.max(a[0], b[0]), Math.max(a[1], b[1]), Math.min(a[2], b[2]), Math.min(a[3], b[3])];

export function index(w, x, z) {
  return x > 0 && z > 0 && x <= w.w && z <= w.h ? (z - 1) * w.w + x - 1 : -1;
}
export const cell = (w, x, z) => w.cells[index(w, x, z)];
export const rect = (w) => [1, 1, w.w + 1, w.h + 1];
export function each(w, r, fn) {
  const [l, t, right, b] = clip(r, rect(w));
  for (let z = t; z < b; z++)
    for (let x = l; x < right; x++) {
      const i = index(w, x, z);
      fn(w.cells[i], x, z, i);
    }
}
