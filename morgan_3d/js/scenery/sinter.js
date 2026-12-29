import { hash, noise } from '../world/math.js';

// One shared strip per tier. The last ring closes over the top.
function rings(mesh, count, tiers, point) {
  let row = mesh.p.length / 3;
  for (let j = 0; j < tiers; j++) {
    for (let i = 0; i < count; i++) {
      point(i, j, (i * 2 * Math.PI) / count);
      if (j) {
        const a = row + i,
          b = row + ((i + 1) % count);
        mesh.quad(a - count, a, b - count, b);
      }
    }
    row += count;
  }
  row -= count;
  for (let i = 2; i < count; i++) mesh.i.push(row, row + i, row + i - 1);
}

function boulder(mesh, x, y, z, r, h, dx, dz, seed, fade = 1) {
  const vein = hash(seed, 0, 8) - 0.62;
  const lean = hash(seed, 0, 7) - 0.5;
  const shape = [
    [-0.32, 0.8],
    [0.47, 1],
    [0.87, 0.74],
    [1, 0.48],
  ];
  const n = r < 0.23 ? 5 : 8;
  rings(mesh, n, r < 0.23 ? 3 : 4, (i, j, angle) => {
    const [t, width] = shape[j];
    const a = angle + seed;
    const radius = width * r * (0.74 + 0.26 * hash(seed, i, 1) + 0.12 * hash(seed, i, j));
    const u = radius * Math.cos(a),
      v = radius * Math.sin(a) * (fade < 1 ? 1.43 : 1);
    const lift = h * (t + 0.18 * hash(seed, i, j + 9) + (lean * u * 0.55) / r);
    mesh.vertex(x + u * dx - v * dz, y + lift, z + u * dz + v * dx, (0.32 + t * 0.65) * fade, vein, 0);
  });
}

function calcite(mesh, x, y, z, r, h, seed, pillar) {
  const first = mesh.p.length;
  const steps = 9 + Math.floor(7 * h);
  const sides = 9;
  rings(mesh, sides, steps + 1, (i, j, angle) => {
    const t = j / steps;
    const skirt = Math.exp(-t * 11);
    const profile = pillar ? 0.45 + 0.69 * t ** 5 : (0.24 + 0.34 * (1 - t)) * (1 - t ** 14) + 0.055;
    const width = r * (profile + 0.44 * skirt) * (0.87 + 0.14 * hash(seed, j, 3) + 0.09 * Math.cos(j * 3));
    const radius = width * (0.91 + 0.17 * hash(seed, i, 1));
    const u = radius * Math.cos(angle) + r * 0.13 * Math.sin(t * 4 + seed);
    const v = radius * Math.sin(angle);
    const lift = h * t - 0.19 * skirt + Math.cos(angle * 3 + t * 5) * 0.018;
    const light = (0.83 + 0.24 * hash(seed, j, 3)) * (1 - skirt * 0.64);
    const shade = pillar ? light * (1 - 0.76 * t ** 9) : light;
    mesh.vertex(x + u, y + lift, z + v, shade, 0.63, 1);
  });
  mesh.columns.push({ first, end: mesh.p.length, y, stride: sides * 3 });
}

/** Form fans of fallen stone and occasional groups of fluted dripstone along a cliff foot. */
export function deposits(mesh, w, cx, cz, dx, dz) {
  let id = 0;
  const rand = () => hash(cx + dx, cz + dz, w.seed + ++id);
  const count = 6 + Math.floor(rand() * 9);
  const focus = 2 * rand() - 1;
  const base = (x, z) => 0.23 * noise(x, z, 19, w.seed + 6) + 0.075 * noise(x, z, 3.3, w.seed + 7);
  for (let i = 0; i < count; i++) {
    const start = mesh.i.length;
    const span = i ? (rand() - 0.5) * 2.7 + focus : focus;
    const r = i ? 0.07 + 0.34 * rand() ** 2 : 0.39 + 0.51 * rand();
    const h = r * (0.46 + rand() * 0.68);
    const d = h > 0.16 ? 0.48 - r * 1.13 : 0.09 + 0.89 * rand() ** 2;
    const x = cx + dx * (2 + d) - dz * span,
      z = cz + dz * (2 + d) + dx * span;
    boulder(mesh, x, base(x, z), z, r, h, dx, dz, Math.floor(rand() * 10000));
    if (r > 0.29) mesh.coarse.push(...mesh.i.slice(start));
  }
  if (rand() > 0.17) return;
  const pillar = rand() < 0.12;
  for (let j = 0; j < 5; j++) {
    const span = focus + (j ? rand() * 1.84 - 0.92 : 0);
    const h = j ? 0.31 + rand() ** 2 * 1.25 : pillar ? 3.37 : 1.3 + 1.42 * rand();
    const d = j ? 0.18 + rand() * 0.08 : pillar ? -0.24 : 0.03;
    const x = cx + dx * (2 + d) - dz * span,
      z = cz + dz * (2 + d) + dx * span;
    const r = pillar && !j ? 0.56 : 0.11 + h * 0.106;
    const start = mesh.i.length;
    calcite(mesh, x, base(x, z), z, r, h, Math.floor(rand() * 10000), pillar && !j);
    if (!j) mesh.coarse.push(...mesh.i.slice(start));
  }
}

/** Fractured blocks run back into the unlit part of the cut. Sink their bases
 * in the lip so they cannot balance above a low point of the profile.
 */
export function crown(mesh, first, stride, dx, dz, seed) {
  const p = mesh.p;
  const phase = hash(p[first * 3] * 8, p[first * 3 + 2] * 8, seed);
  for (let j = 1; j <= 12; j += 3) {
    const k = (first + stride * j + stride - 2) * 3;
    const key = Math.floor(phase * 1000) + j;
    if (hash(key, 11, seed) < 0.43) continue;
    const r = 0.35 + hash(key, 5, seed) * 0.42;
    const start = mesh.i.length;
    const x = p[k] - dx * 0.13,
      z = p[k + 2] - dz * 0.13;
    const y = Math.min(3.32, Math.min(p[k + 1], p[k - 2]) - 0.27);
    boulder(mesh, x, y, z, r, r * 0.68, dx, dz, key, 0.3 + phase * 0.46);
    if (r > 0.58) mesh.coarse.push(...mesh.i.slice(start));
  }
}
