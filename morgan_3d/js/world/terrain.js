import { axis, byte, clamp, mix, smooth, noise, clip, expand, rect } from './math.js';
import { outline, fields } from './outline.js';
import { terrainFields, groundHeight, stamp, terraces, landings } from './relief.js';

function rgb(box, rate) {
  const [x, z, r, b] = box,
    width = (r - x) * rate,
    height = (b - z) * rate;
  return { width, height, data: new Uint8Array(width * height * 3) };
}

export function initTerrain(w) {
  const box = expand(rect(w), w.closed ? 0 : 8).map((x) => x * 4);
  const [x, z, r, b] = box;
  w.mask = box;
  w.far = w.closed ? box : expand(box, 608);
  w.xs = axis(x, r, w.closed);
  w.zs = axis(z, b, w.closed);
  w.nx = w.xs.length;
  w.nz = w.zs.length;
  w.offset = (w.nx - 1 - (r - x) * 2) / 2;
  w.heights = new Float32Array(w.nx * w.nz);
  w.height = new Uint16Array(w.heights.length);
  // Fixed quantisation allows an edited patch to be uploaded in isolation.
  w.lo = -24;
  w.hi = w.closed ? 8 : 256;
  w.masks = {
    mask1: rgb(box, 4),
    mask2: rgb(box, 4),
    mask3: rgb(box, 4),
    biome: rgb(box, 4),
    surface: rgb(box, 4),
    far: rgb(w.far, 0.5),
    flow: rgb(box, 1),
  };
  w.channels = {
    mask1: ['water distance ±4m', 'paving distance ±4m', 'dirt path'],
    mask2: ['forest', 'rock', 'foothill'],
    mask3: ['pasture', 'fine variation', 'broad variation'],
    biome: ['sand', 'dry earth', 'swamp'],
    surface: ['wet strip', 'ash', 'tone or cave darkness'],
    far: ['water distance ±8m', 'paving distance ±8m', 'forest'],
    flow: ['velocity X ±1', 'velocity Z ±1', 'speed'],
  };
}

function grid(w, f, area) {
  const a = new Float64Array(fields.length),
    [x0, z0] = w.mask;
  const range = area.map((v, i) => {
    if (v === w.mask[i]) return i < 2 ? 0 : i === 2 ? w.nx : w.nz;
    return 2 * (v - (i % 2 ? z0 : x0)) + w.offset;
  });
  const [l, t, r, b] = range;
  for (let j = t; j < b; j++)
    for (let i = l; i < r; i++) {
      const x = w.xs[i],
        z = w.zs[j],
        out = terrainFields(w, f, x, z, a);
      w.heights[j * w.nx + i] = groundHeight(w, x, z, a, out);
    }
  terraces(w, area, f);
  for (const g of w.groups) stamp(w, g, area, f);
  landings(
    w,
    area.map((v) => v / 4),
  );
  const scale = 65535 / (w.hi - w.lo);
  for (let j = t; j < b; j++)
    for (let i = l; i < r; i++) {
      const k = j * w.nx + i;
      w.height[k] = Math.round(clamp((w.heights[k] - w.lo) * scale, 0, 65535));
    }
  return range;
}

function near(w, f, area) {
  const [l, t, r, b] = area,
    [x0, z0] = w.mask,
    m = w.masks;
  const layers = [m.mask1, m.mask2, m.mask3, m.biome, m.surface].map((k) => k.data);
  const stride = m.mask1.width;
  // Evaluate expensive functions at mesh spacing and bilinearly reconstruct
  // pixel-centred samples at the renderer's four texels per metre.
  const n = 2 * (r - l) + 1,
    count = layers.length * 3;
  const a = new Float64Array(fields.length);
  let prev = new Float32Array(n * count),
    line = new Float32Array(n * count);
  for (let z = t; z <= b; z += 0.5) {
    for (let x = l, p = 0; x <= r; x += 0.5) {
      terrainFields(w, f, x, z, a);
      const k = (w.offset + 2 * (z - z0)) * w.nx + w.offset + 2 * (x - x0);
      const y = w.heights[k],
        rock = smooth(0.6, 5.4, y) * smooth(0.5, 2, a[0]);
      line[p++] = 0.5 + a[0] / 8;
      line[p++] = 0.5 + a[1] / 8;
      line[p++] = a[2];
      line[p++] = a[3];
      line[p++] = w.closed ? a[9] : rock;
      line[p++] = a[7];
      line[p++] = a[8];
      line[p++] = 0.5 + 0.5 * noise(x, z, 10, w.seed + 22);
      line[p++] = 0.5 + 0.5 * noise(x, z, 32, w.seed + 23);
      line[p++] = a[4];
      line[p++] = a[5];
      line[p++] = a[6];
      line[p++] = smooth(1.55, 0.14, Math.abs(a[0] - 0.42));
      line[p++] = a[13];
      line[p++] = w.closed ? smooth(1, 4.9, y) : a[12];
    }
    if (z > t) {
      for (let v = 0; v < 2; v++) {
        const tz = 0.25 + 0.5 * v;
        let dest = 3 * ((4 * (z - z0) - 2 + v) * stride + 4 * (l - x0));
        for (let i = 0; i < n - 1; i++, dest += 6) {
          for (let j = 0; j < layers.length; j++) {
            const target = layers[j];
            for (let c = 0; c < 3; c++) {
              const k = i * count + j * 3 + c;
              const a0 = mix(prev[k], line[k], tz),
                a1 = mix(prev[k + count], line[k + count], tz);
              target[dest + c] = byte(0.75 * a0 + 0.25 * a1);
              target[dest + c + 3] = byte(0.25 * a0 + 0.75 * a1);
            }
          }
        }
      }
    }
    const temp = line;
    line = prev;
    prev = temp;
  }
}

function wide(w, f, area) {
  const a = new Float64Array(fields.length),
    [x0, z0] = w.far,
    far = w.masks.far;
  for (let z = area[1] + 1; z < area[3]; z += 2)
    for (let x = area[0] + 1; x < area[2]; x += 2) {
      terrainFields(w, f, x, z, a);
      const k = 3 * (((z - z0 - 1) / 2) * far.width + (x - x0 - 1) / 2);
      far.data[k] = byte(0.5 + a[0] / 16);
      far.data[k + 1] = byte(0.5 + a[1] / 16);
      far.data[k + 2] = byte(a[3]);
    }
}

function flow(w, area) {
  const { flow, mask1 } = w.masks,
    m = mask1.data;
  const [l, t, r, b] = area,
    [x0, z0] = w.mask,
    river = w.water.kind === 'river';
  const at = (x, z) =>
    m[3 * (clamp(z, 0, flow.height - 1) * 4 * mask1.width + clamp(x, 0, flow.width - 1) * 4) + 6 * (1 + mask1.width)];
  for (let z = t - z0; z < b - z0; z++)
    for (let x = l - x0; x < r - x0; x++) {
      const k = 3 * (x + flow.width * z);
      let dx = at(x, z - 2) - at(x, z + 2),
        dz = at(x + 2, z) - at(x - 2, z);
      const sign = dz - 0.55 * dx < 0 ? -1 : 1;
      dx = sign * dx - 16;
      dz = sign * dz + 28;
      const norm = Math.sqrt(dx * dx + dz * dz);
      flow.data[k] = byte(0.5 + (0.5 * dx) / norm);
      flow.data[k + 1] = byte(0.5 + (0.5 * dz) / norm);
      flow.data[k + 2] = river ? byte(0.17 + 0.83 * smooth(0, 112, at(x, z))) : 0;
    }
}

// A changed edge strip controls its entire continuation. The opposite
// edge and the intervening playable land retain their buffers.
function band(box, area, sides) {
  if (!sides) return area;
  const [left, top, right, bottom] = sides;
  const vertical = left || right,
    horizontal = top || bottom;
  return [
    left || horizontal ? box[0] : area[0],
    top || vertical ? box[1] : area[1],
    right || horizontal ? box[2] : area[2],
    bottom || vertical ? box[3] : area[3],
  ];
}

export function terrain(w, region, sides) {
  const r = region ?? rect(w);
  const pad = region && w.kind === 'highland' ? 9 : 5;
  const f = outline(w, expand(sides ? rect(w) : r, pad));
  const metres = r.map((x) => x * 4);
  const area = region ? band(w.mask, metres, sides) : w.mask;
  const far = region ? band(w.far, metres, sides) : w.far;
  const vertices = grid(w, f, area);
  near(w, f, area);
  wide(w, f, far);
  const currents = clip(expand(area, 2), w.mask);
  flow(w, currents);
  return { vertices, masks: area, flow: currents, far };
}
