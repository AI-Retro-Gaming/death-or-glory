import { crown, deposits } from './sinter.js';
import { cell, clamp, dirs, noise, smooth } from '../world/math.js';

const solid = (w, x, z) => cell(w, x, z)?.ground === 'nothing';

// At a turn both faces share the same mitre. With diagonal contacts the two
// outcrops get separate corners, leaving a narrow cleft between them.
function corner(w, x, z, dx, dz) {
  const a = solid(w, x + dx, z);
  const b = solid(w, x, z + dz);
  const diagonal = solid(w, x + dx, z + dz);
  if (a && b) return diagonal ? [0, 0] : [-dx, -dz];
  if (diagonal && (a || b)) return [a ? dx : -dx, b ? dz : -dz];
  return [a && !b ? 0 : -dx, b && !a ? 0 : -dz];
}

// Fractional elevation, recess into the cliff, ambient exposure.
// Narrow beds alternate with thick layers of more resistant rock.
const beds = [
  [-0.16, 0.08, 0.13],
  [0.04, 0.05, 0.38],
  [0.16, 0.21, 0.78],
  [0.23, 0.49, 0.63],
  [0.26, 0.58, 0.28],
  [0.29, 0.36, 0.71],
  [0.48, 0.45, 0.9],
  [0.57, 0.68, 0.46],
  [0.6, 0.71, 0.24],
  [0.64, 0.22, 0.65],
  [0.71, 0.14, 1],
  [0.88, 0.27, 1],
  [0.92, 0.41, 0.49],
  [0.95, 0.33, 0.88],
  [1, 0.57, 0.95],
  [0.97, 0.93, 0.33],
  [0.9, 1.4, 0],
];

function section(mesh, w, x, z, dx, dz) {
  const s = w.seed;
  const fold = noise(x, z, 2.7, s + 17);
  const breakage = noise(x, z, 0.84, s + 13);
  const joint = Math.max(0, 1 - 9 * Math.abs(breakage));
  const grade = noise(x, z, 7, s + 14);
  const rise = 3.48 + 0.69 * fold + 0.45 * breakage + 0.24 * grade;
  const column = 0.48 * noise(x, z, 1.7, s) + 0.18 * breakage + 0.31 * joint;
  const first = mesh.p.length / 3;
  for (let k = 0; k < beds.length; k++) {
    const [t, offset, light] = beds[k];
    const layer = noise(x, z, 2.8, s + Math.floor(t * 3) + 19);
    const facet = noise(x, z, 0.4, s + k + 23);
    const depth = clamp(offset + column + layer * 0.35 + 0.16 * facet, -0.3, 1.29);
    const y = rise * t + 0.32 * Math.sin(t * 3.14) * grade + 0.091 * facet;
    const end = k === beds.length - 1;
    const d = end ? 1.48 : Math.max(depth, y - 3.26, k === 15 ? 0.72 : -0.3);
    const exposure = light * (1 - joint * 0.57) * clamp(1.25 - d * 0.49, 0.4, 1);
    mesh.vertex(x + dx * d, end ? 3.15 : Math.min(y, 4.22), z + dz * d, exposure, grade + 0.31 * layer, 0);
  }
  return first;
}

function cliff(mesh, w, u, v) {
  const cx = 4 * u + 2,
    cz = 4 * v + 2;
  const centre = mesh.vertex(cx, 3.15, cz, 0, 0, 0);
  for (const [dx, dz] of dirs) {
    const start = corner(w, u, v, dx + dz, dz - dx);
    const end = corner(w, u, v, dx - dz, dz + dx);
    const exposed = !solid(w, u + dx, v + dz);
    if (exposed && cell(w, u + dx, v + dz)) deposits(mesh, w, cx, cz, dx, dz);
    const steps = exposed ? 14 : 1;
    let prev, last, first;
    for (let j = 0; j <= steps; j++) {
      const t = (4 * j) / steps - 2;
      const x = cx + 2 * dx - t * dz,
        z = cz + 2 * dz + t * dx;
      const a = Math.max(0, 1 - (j * 2.55) / steps),
        b = Math.max(0, (2.55 * j) / steps - 1.55);
      const nx = start[0] * a + end[0] * b - dx * (1 - a - b);
      const nz = start[1] * a + end[1] * b - dz * (1 - a - b);
      let top;
      if (exposed) {
        const base = section(mesh, w, x, z, nx, nz);
        if (!j) first = base;
        else if (!(j % 2)) {
          const a = first + (j - 2) * beds.length;
          const levels = [0, 2, 4, 7, 10, 12, 14, 15, 16];
          for (let k = 1; k < levels.length; k++) {
            const l = levels[k - 1],
              h = levels[k];
            mesh.coarse.push(a + l, a + h, base + l, base + l, a + h, base + h);
          }
        }
        top = base + beds.length - 1;
        if (j) {
          for (let k = 0; k < beds.length - 1; k++) {
            mesh.quad(prev + k, prev + k + 1, base + k, base + k + 1);
          }
        }
        prev = base;
      } else {
        top = mesh.vertex(x + nx * 1.48, 3.15, z + nz * 1.48, 0, 0, 0);
      }
      if (j) {
        mesh.i.push(centre, top, last);
        mesh.coarse.push(centre, top, last);
      }
      last = top;
    }
    if (exposed) crown(mesh, first, beds.length, dx, dz, w.seed);
  }
}

function pavement(mesh, w, u, v) {
  for (let b = 0; b <= 8; b++) {
    for (let a = 0; a <= 8; a++) {
      const i = (u - 1) * 8 + a,
        j = (v - 1) * 8 + b;
      const x = w.xs[i],
        z = w.zs[j];
      const h = w.heights[j * w.nx + i];
      // Continue the floor under the recessed ledges, past the landing.
      const y = 0.23 * noise(x, z, 19, w.seed + 6) + 0.075 * noise(x, z, 3.3, w.seed + 7);
      const rim = Math.min(a, b, 8 - a, 8 - b);
      const shade = 1 - 0.84 * smooth(0.04, 2.3, h - y);
      const n = mesh.vertex(x, rim && !solid(w, u, v) ? h : y, z, shade, 0, 0);
      if (a && b) mesh.quad(n - 10, n - 1, n - 9, n);
    }
  }
}

/** Tile-local surfaces. All shared profiles are addressed by world coordinates. */
export function carve(w, bounds) {
  const wall = new Surface(),
    floor = new Surface();
  const [left, top, right, bottom] = bounds;
  for (let z = top; z < bottom; z++) {
    for (let x = left; x < right; x++) {
      if (solid(w, x, z)) cliff(wall, w, x, z);
      pavement(floor, w, x, z);
    }
  }
  protectSightlines(w, wall.p);
  trimColumns(wall);
  return { wall: wall.pack(), floor: floor.pack() };
}

function trimColumns(wall) {
  // Keep the rings in order when a view across the aisle limits the height.
  for (const { first, end, y, stride } of wall.columns) {
    let cap = Infinity;
    for (let i = end - stride + 1; i < end; i += 3) cap = Math.min(cap, wall.p[i]);
    const tiers = (end - first) / stride;
    for (let row = 0; row < tiers; row++) {
      const t = row / (tiers - 1);
      for (let i = first + row * stride + 1; i < first + (row + 1) * stride; i += 3) {
        wall.p[i] = Math.min(wall.p[i], y + (cap - y) * t - 0.19 * Math.exp(-t * 11));
      }
    }
  }
}

class Surface {
  p = [];
  i = [];
  tone = [];
  coarse = [];
  columns = [];

  vertex(x, y, z, light, vein, type) {
    this.tone.push(light, vein, type);
    return this.p.push(x, y, z) / 3 - 1;
  }

  quad(a, b, c, d) {
    this.i.push(a, b, c, c, b, d);
  }

  pack() {
    const position = new Float32Array(this.p);
    const full = this.i.length;
    const Type = this.p.length < 196608 ? Uint16Array : Uint32Array;
    const index = new Type(full + this.coarse.length);
    index.set(this.i);
    index.set(this.coarse, full);
    const normal = normals(position, index.subarray(0, full));
    return { position, index, tone: new Float32Array(this.tone), normal, full };
  }
}

// Angle changes come from the creases in the profile. Accumulate area-weighted
// face normals here so uploading a new chunk does not walk its triangles again.
function normals(p, index) {
  const n = new Float32Array(p.length);
  for (let i = 0; i < index.length; i += 3) {
    const a = 3 * index[i],
      b = 3 * index[i + 1],
      c = 3 * index[i + 2];
    const u = p[b] - p[a],
      v = p[b + 1] - p[a + 1],
      w = p[b + 2] - p[a + 2];
    const x = p[c] - p[a],
      y = p[c + 1] - p[a + 1],
      z = p[c + 2] - p[a + 2];
    const nx = v * z - w * y,
      ny = w * x - u * z,
      nz = u * y - v * x;
    for (let j = i; j < i + 3; j++) {
      const k = 3 * index[j];
      n[k] += nx;
      n[k + 1] += ny;
      n[k + 2] += nz;
    }
  }
  for (let i = 0; i < n.length; i += 3) {
    const len = Math.sqrt(n[i] ** 2 + n[i + 1] ** 2 + n[i + 2] ** 2) || 1;
    n[i] /= len;
    n[i + 1] /= len;
    n[i + 2] /= len;
  }
  return n;
}

// Compare the 45-degree silhouette from adjacent landings against the original
// terrain. Intersect the ray with successive half-metre grid lines, where the
// old triangle and the bilinear height agree. Leave room for interpolation.
function skyline(w, u, v, dx, dz, distance) {
  const k = (8 * v - 4) * w.nx + 8 * u - 4;
  const extent = Math.max(Math.abs(dx), Math.abs(dz));
  let top = w.heights[k];
  for (let step = 4; step <= 8; step++) {
    const scale = step / extent;
    if (scale * distance > 9) break;
    const a = Math.abs(dx) === extent ? Math.sign(dx) * step : dx * scale;
    const b = Math.abs(dz) === extent ? Math.sign(dz) * step : dz * scale;
    const x = Math.floor(a),
      z = Math.floor(b);
    const j = k + x + z * w.nx;
    const h = w.heights[j];
    const height = h + (w.heights[j + 1] - h) * (a - x) + (w.heights[j + w.nx] - h) * (b - z);
    if (height > 0) top = Math.max(top, height - 0.5 * distance * scale);
  }
  return top + distance - 0.33;
}

function protectSightlines(w, positions) {
  for (let i = 0; i < positions.length; i += 3) {
    if (positions[i + 1] < 1.25) continue;
    const x = positions[i],
      z = positions[i + 2];
    const u = Math.floor(x / 4),
      v = Math.floor(z / 4);
    for (let b = v - 1; b <= v + 1; b++) {
      for (let a = u - 1; a <= u + 1; a++) {
        const dx = x - 4 * a - 2,
          dz = z - 4 * b - 2;
        const d = Math.sqrt(dx * dx + dz * dz);
        if (positions[i + 1] + 0.5 < d || !cell(w, a, b)?.walk) continue;
        // Reserve a sector on either side for the interiors of coarse triangles.
        for (let j = -2; j <= 2; j++) {
          const x = dx - j * 0.094 * dz,
            z = dz + j * 0.094 * dx;
          const ray = Math.sqrt(x * x + z * z);
          positions[i + 1] = Math.min(positions[i + 1], skyline(w, a, b, x, z, ray) - ray + d);
          if (positions[i + 1] < d - 0.46) break;
        }
      }
    }
  }
}
