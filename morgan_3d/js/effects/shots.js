import { shaft, ball, blade, spear, sword, axe, mace } from './models.js';
import { glow, spark, star, smoke, comet } from './particles.js';
import { arcane, cold, frostMist, gold, hot, poison, rand, spread, white } from './bursts.js';
import { splash } from './water.js';
import { wound } from './gore.js';

const iron = [0.11, 0.1, 0.093],
  rock = [0.38, 0.31, 0.26],
  powder = [0.32, 0.3, 0.28],
  streak = [1.11, 0.88, 0.56];
/** What each does to a body, see scene/wounds.js. */
const HARMS = {
  ...{
    arrow: 'pierce',
    bolt: 'pierce',
    bullet: 'pierce',
    star: 'pierce',
    spear: 'pierce',
    sword: 'cut',
    axe: 'cleave',
  },
  ...{ ball: 'blast', stone: 'crush', mace: 'crush', fire: 'burn', flame: 'burn', spark: 'shock', spit: 'acid' },
};
export const harmOfShot = (kind) => HARMS[kind] ?? HARMS.arrow;
// metres per second, rise as a fraction of range, mesh, size, tint
const kinds = {
  arrow: [34, 0.064, shaft, 1, white],
  bolt: [49, 0.025, shaft, 0.77, white],
  bullet: [97, 0.004, ball, 0.032, iron],
  ball: [24, 0.193, ball, 0.155, iron],
  fire: [32, 0.07, shaft, 1, white],
  flame: [22, 0.09],
  spark: [35, 0.044],
  stone: [19, 0.18, ball, 0.117, rock],
  spit: [18, 0.114, ball, 0.104, poison],
  star: [29, 0.035, blade, 0.225, white],
  spear: [26, 0.04, spear, 1, white],
  sword: [20, 0.05, sword, 1.15, white],
  axe: [20, 0.06, axe, 1.15, white],
  mace: [20, 0.06, mace, 1.15, white],
};

function muzzle(e, p, t, k) {
  const { x, y, z } = p;
  e.emit(star, x, y, z, t, 0.16, 0.61 * k, 1.16 * k, hot);
  e.emit(glow, x, y, z, t, 0.142, 0.41 * k, 1.7 * k, hot);
  e.lamp(x, y, z, t, 0.21, 4.8 * k, hot);
  e.sparks(x, y, z, t, 10 * k, gold, 0.45 * k);
  for (let i = 0; i < 7 * k; i++) {
    e.emit(
      smoke,
      x,
      y,
      z,
      t + rand(0.06),
      0.63 + rand(0.91),
      0.1,
      k * (0.54 + rand(0.42)),
      powder,
      0.28,
      0.08,
      spread(1.51 * k),
      rand(1.52),
      spread(1.51 * k),
      1.76,
      0.25,
      spread(1.1),
    );
  }
}

function trail(e, kind, x, y, z, t, r, color, i) {
  if (kind === 'rocket' || kind === 'large') {
    e.emit(
      smoke,
      x,
      y,
      z,
      t,
      0.67 + rand(0.5),
      0.12 * r,
      0.49 * r,
      powder,
      0.34,
      0,
      spread(0.17),
      rand(0.27),
      spread(0.17),
      1,
      0.21,
    );
    if (i % 3 === 0) e.sparks(x, y, z, t, 1, hot, 0.29);
    return;
  } else if (kind === 'magic' || kind === 'freeze' || kind === 'spark') {
    e.emit(
      star,
      x + spread(0.18),
      y + spread(0.18),
      z + spread(0.18),
      t,
      0.46 + rand(0.27),
      0.24 * r,
      0.025,
      color,
      0.96,
      1,
      0,
      0.19,
      0,
      0,
      0,
      1.3,
    );
    if (kind === 'freeze') e.mist(x, y, z, t, 0.42 * r, frostMist, 0.29, 0.55, 0.22);
  } else if (kind === 'spit') {
    e.emit(spark, x, y, z, t, 0.29, 0.073, 0.011, color, 0.72, 0.46, spread(0.3), 0, spread(0.3), 0, -7);
  } else {
    e.flame(x, y, z, t, 0.38 * r, 0.19 + rand(0.19));
    if (i % 4 === 0) e.mist(x, y, z, t + 0.055, 0.38 * r, undefined, 0.26, 0.78, 0.5);
  }
  const magic = kind === 'magic' || kind === 'spark';
  e.emit(glow, x, y, z, t, magic ? 0.31 : 0.104, 0.39 * r, 0.032, color, 0.78);
}

// Sample by distance at cast time, independently of the display rate.
export function flight(e, kind, from, to, start, duration, r, bow, side = 0, detail = 1) {
  const dx = to.x - from.x,
    dy = to.y - from.y,
    dz = to.z - from.z;
  const len = Math.hypot(dx, dy, dz),
    flat = Math.hypot(dx, dz) || 1;
  const arc = Math.min(len * bow, e.closed ? 2.35 : 12) * 4;
  const color =
    kind === 'magic' || kind === 'spark' ? arcane : kind === 'freeze' ? cold : kind === 'spit' ? poison : hot;
  if (kind === 'rocket' || kind === 'large') {
    e.emit(comet, from.x, from.y, from.z, start, duration, 0.41 * r, 1.83 * r, hot, 1, 1, dx, dy, dz, arc, side);
  }
  const count = Math.min(Math.ceil(185 * detail), Math.ceil((len + Math.abs(side)) * 5 * detail) + 1);
  for (let i = 0; i <= count; i++) {
    const k = i / count,
      h = k * (1 - k);
    const x = from.x + dx * k - (dz / flat) * side * h * 4,
      z = from.z + dz * k + (dx / flat) * side * h * 4;
    trail(e, kind, x, from.y + dy * k + arc * h, z, start + duration * k, r, color, i);
  }
  e.lamp(
    from.x,
    from.y,
    from.z,
    start,
    duration,
    (detail < 1 ? 3.23 : 4.3) * r,
    color,
    0.68,
    0,
    dx,
    dy,
    dz,
    arc,
    0.24,
    side,
  );
}

export function shoot(e, name, from, to, { late = 0, misses = false, seconds, blood }) {
  const kind = Object.hasOwn(kinds, name) ? name : 'arrow';
  const [speed, bow, model, size, tint] = kinds[kind];
  const { x, y, z } = from,
    dx = to.x - x,
    dy = to.y - y,
    dz = to.z - z;
  const len = Math.hypot(dx, dy, dz),
    duration = seconds ?? Math.max(0.045, len / speed),
    end = late + duration;
  const arc = 4 * Math.min(len * bow, e.closed ? 2.35 : 12);
  const stick = misses && [shaft, spear].includes(model) && to.y > e.water && to.y <= e.top(to.x, to.z) + 0.2;
  if (model)
    e.models.push(x, y, z, e.time + late, dx, dy, dz, duration + (stick ? 4 : 0), duration, arc, size, 0, tint, model);
  if (kind === 'bullet' || kind === 'ball') muzzle(e, from, late, kind === 'ball' ? 1.6 : 1);
  if (['flame', 'fire', 'spark', 'spit'].includes(kind)) {
    flight(e, kind, from, to, late, duration, kind === 'flame' ? 1.42 : 0.81, bow);
  } else if (!(model > spear)) {
    const steps = Math.min(120, Math.ceil(duration * 65));
    for (let i = 0; i < steps; i++) {
      const k = i / steps,
        v = 0.22 / Math.max(0.01, duration);
      e.emit(
        spark,
        x + dx * k,
        y + dy * k + arc * k * (1 - k),
        z + dz * k,
        late + k * duration,
        0.088,
        0.031,
        0.007,
        kind === 'bullet' ? hot : streak,
        kind === 'bullet' ? 0.87 : 0.62,
        0.56,
        dx * v,
        (dy + arc * (1 - 2 * k)) * v,
        dz * v,
      );
    }
  }
  impact(e, kind, to, end, misses, {
    blood,
    way: { x: dx / (Math.hypot(dx, dz) || 1), z: dz / (Math.hypot(dx, dz) || 1) },
  });
  return end;
}
function impact(e, kind, p, t, misses, body) {
  const { x, y, z } = p;
  if (y <= e.water + 0.07 && e.floor(x, z) < e.water) {
    splash(e, x, e.water, z, 26, kind === 'ball' ? 1.71 : 0.82, t);
  } else if (kind === 'ball' || kind === 'flame' || kind === 'fire') {
    const r = kind === 'ball' ? 1.39 : kind === 'flame' ? 0.95 : 0.54;
    e.blast(x, Math.max(e.top(x, z), y - 0.48), z, t, r, 0.72);
    if (kind === 'ball') e.shake(t, 0.58, 0.9);
  } else if (kind === 'spark' || kind === 'spit') {
    const color = kind === 'spark' ? arcane : poison;
    e.emit(glow, x, y, z, t, 0.36, 0.57, 1.54, color);
    e.sparks(x, y, z, t, 19, color, 0.56);
    e.lamp(x, y, z, t, 0.43, 4, color);
    if (kind === 'spit') e.mist(x, y, z, t, 0.78, poison, 0.3, 0.86, 0.44);
  } else if (misses) {
    e.dust(x, z, t, 7, 0.48);
    e.dirt(x, y + 0.13, z, t, 8, 0.71);
  } else {
    wound(e, p, { ...body, heavy: kind === 'stone', t });
    if (['bullet', 'star', 'sword', 'axe'].includes(kind)) e.sparks(x, y, z, t, 8, gold, 0.48);
  }
}
