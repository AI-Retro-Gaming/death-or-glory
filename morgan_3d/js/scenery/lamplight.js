import * as THREE from 'three';
import { cell, dirs, hash, noise } from '../world/math.js';

const away = (list, x, z, r) => list.every((o) => (o.x - x) ** 2 + (o.z - z) ** 2 > r * r);

// Three lobes, offset along a fault. The pavement shader cuts the shore into the gravel.
function spring(pools, x, z, seed, rand) {
  if (!away(pools, x, z, 16)) return;
  const a = rand(9) * Math.PI;
  const r = 2.7 + rand(10) * 1.9;
  for (const t of [-0.68, 0, 0.64]) {
    const d = r * t;
    pools.push({
      x: x + d * Math.cos(a),
      z: z + d * Math.sin(a) + 0.7 * noise(x, d, 2, seed),
      r: r * (1 - 0.6 * Math.abs(t)),
    });
  }
}

/** Choose light, mineral and spring sites by the surrounding floor and the exposed face. */
export function caveSites(w) {
  const lights = [],
    pools = [],
    growth = [],
    candidates = [];
  for (let i = 0; i < w.cells.length; i++) {
    const c = w.cells[i];
    if (!c.walk || c.thing) continue;
    const u = (i % w.w) + 1,
      v = Math.floor(i / w.w) + 1;
    const x = u * 4 + 2,
      z = v * 4 + 2;
    const rand = (n) => hash(i, n, w.seed);
    let open = 0;
    for (const [dx, dz] of dirs) {
      const near = cell(w, u + dx, v + dz);
      if (near?.walk) open++;
      if (near?.ground !== 'nothing') continue;
      const a = x + 1.75 * dx,
        b = z + 1.75 * dz;
      if (rand(1) < 0.24 && away(lights, a, b, 13.53)) {
        lights.push({ x: a, y: 1.9 + rand(2) * 0.36, z: b, dx, dz, strength: 1 });
      } else if (rand(3) < 0.27) {
        const span = 2.1 * rand(5) - 1.05;
        candidates.push({ x: a - dz * span, z: b + dx * span, dx, dz, seed: i, crystal: rand(4) < 0.57 });
      }
    }
    if (open >= 3 && rand(7) < 0.056) spring(pools, x, z, w.seed, rand);
  }
  for (const o of candidates) {
    if (away(lights, o.x, o.z, 7.5) && away(growth, o.x, o.z, 9.5)) growth.push(o);
  }
  return { lights, pools, growth };
}

/** Store a dominant source per half metre. Decode its vector at the fragment
 * so the same baked field models the undersides and tops of ledges differently.
 */
export function irradiance(w) {
  const { nx, nz } = w;
  const data = new Uint8Array(nx * nz * 4);
  const texture = new THREE.DataTexture(data, nx, nz);
  const score = new Float32Array(nx * nz);
  function paint({ x, z, dx, dz, y, crystal }) {
    const kind = y ? 1 : crystal ? 2 : 3;
    const reach = y ? 8 : crystal ? 5 : 3.6;
    const cx = x - dx * 0.43,
      cz = z - dz * 0.43;
    const l = Math.max(0, Math.floor((cx - reach - w.xs[0]) * 2));
    const t = Math.max(0, Math.floor((cz - reach - w.zs[0]) * 2));
    for (let j = t; j < nz && w.zs[j] <= cz + reach; j++) {
      for (let i = l; i < nx && w.xs[i] <= cx + reach; i++) {
        const a = cx - w.xs[i],
          b = cz - w.zs[j];
        const behind = Math.max(0, -(a * dx + b * dz) - 1.25);
        const f = 1 - (a * a + b * b + 19 * behind * behind) / (reach * reach);
        const k = j * nx + i;
        if (f <= score[k]) continue;
        score[k] = f;
        data[k * 4] = Math.round(128 + a * 15);
        data[k * 4 + 1] = Math.round(128 + b * 15);
        data[k * 4 + 2] = Math.round((y || (crystal ? 0.86 : 0.44)) * 100);
        data[k * 4 + 3] = kind;
      }
    }
  }
  function bake({ lights, growth }) {
    data.fill(0);
    score.fill(0);
    lights.forEach(paint);
    growth.forEach(paint);
    texture.needsUpdate = true;
  }
  return { texture, bake };
}
