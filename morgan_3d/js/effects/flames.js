import { beam, glow } from './particles.js';
import { scorch, wave } from './traces.js';
import { arcane, hot, rand, spread } from './bursts.js';
import { flight } from './shots.js';

export function fireground(o, c, t) {
  const { e, k, id, detail, ux, uz } = o,
    { x, y, z } = c;
  const wind = id === 4;
  e.mark(scorch, x, y, z, t, 12, 2.54);
  e.lamp(x, y + 1, z, t, wind ? 1.07 : 2.52, 4.48, hot, 0.84, 0.47);
  for (let j = 0; j < (wind ? 28 : 71) * detail * k; j++) {
    const a = spread(1.81),
      b = spread(1.81);
    if (!wind && a * a + b * b < 0.92) continue;
    const at = t + (wind ? 0.18 + (a * ux + b * uz) * 0.11 : rand(1.62 * k));
    const v = wind ? 3.4 + rand(3.5) : 0;
    const size = (0.44 + rand(0.56)) * k;
    e.flame(x + a, y + 0.17, z + b, at, size, 0.38 + rand(wind ? 0.29 : 0.49), ux * v, uz * v);
    if (j % 6 === 0) e.mist(x + a, y + 0.83, z + b, at, 1.23, undefined, 0.25, 1.76);
    if (j % 5 === 0) e.sparks(x + a, y + 0.57, z + b, at, 2, hot, 0.72);
  }
}

export function ray(o, c, t) {
  const { e, k, from, count } = o,
    { x, y, z } = c;
  const duration = 1.2 / count;
  const n = Math.ceil(duration * 33);
  for (let i = 0; i < n; i++) {
    const a = (i / n) * 6.283,
      r = count === 1 ? 1.12 : 0.37;
    const u = x + r * Math.sin(a),
      v = z + r * Math.cos(a),
      at = t + (i * duration) / n;
    e.emit(
      beam,
      from.x,
      from.y,
      from.z,
      at,
      0.079,
      0.29 * k,
      0.21 * k,
      hot,
      0.56,
      0.93,
      u - from.x,
      y + 0.49 - from.y,
      v - from.z,
    );
    e.emit(glow, u, y + 0.6, v, at, 0.19, 0.88 * k, 0.43, hot, 0.77);
    e.flame(u, y + 0.19, v, at, 0.68 * k);
  }
  e.lamp(x, y + 1, z, t, duration + 0.62, 6.48, hot, 0.91, 0.37);
  e.mark(scorch, x, y, z, t, 9, 1.78 * k);
  e.sparks(x, y + 0.48, z, t, 14 * k, hot, 0.92);
  e.mist(x, y + 0.48, z, t + 0.13, 1.2);
}

export function impact(o, c, t, i) {
  const { e, k, id, detail, to } = o,
    { x, y, z } = c;
  if (id === 12) {
    e.emit(glow, x, y + 1, z, t, 0.36, 0.61 * k, 2.37, arcane, 0.92);
    e.lamp(x, y + 1, z, t, 0.61, 6.48, arcane);
    e.sparks(x, y + 0.98, z, t, 36 * k * detail, arcane, 0.91);
    e.mark(wave, x, y, z, t, 0.66, 2.83 * k, arcane);
  } else {
    if (i === 0) {
      const r = (id === 17 ? 2.21 : 1.55) * k;
      e.blast(to.x, to.y, to.z, o.duration, r);
      e.shake(o.duration, 0.76, r * 0.74);
    }
    if (Math.hypot(x - to.x, z - to.z) > 1.9) {
      e.lamp(x, y + 0.76, z, t, 0.68, 4.13, hot, 0.76);
      e.mark(scorch, x, y, z, t, 8, 1.66 * k);
      e.sparks(x, y + 0.34, z, t, 16 * detail, hot, 0.79);
      e.dirt(x, y, z, t, 6, 0.76);
      for (let j = 0; j < 5; j++) e.flame(x + spread(0.93), y + 0.21, z + spread(0.93), t + rand(0.18), 0.67 * k);
    }
    for (let j = 0; j < 17 * detail; j++)
      e.flame(x + spread(1.41), y + 0.18, z + spread(1.41), t + rand(1.64), 0.36 + rand(0.37));
  }
}

// In dense salvos the shock front of one explosion can reach several nearby cells.
function secondary(o, c, t) {
  const { e, k } = o,
    { x, y, z } = c;
  for (const strike of o.salvo) {
    const p = strike.center;
    const d = Math.hypot(x - p.x, y - p.y, z - p.z);
    if (strike.neighbors >= 3 || t - strike.time > 0.38 || d > 5.85) continue;
    strike.neighbors++;
    const at = strike.time + d * 0.034;
    e.mark(scorch, x, y, z, at, 7, 1.34 * k);
    e.sparks(x, y + 0.26, z, at, 11, hot, 0.75);
    e.emit(glow, x, y + 0.42, z, at, 0.21, 0.63, 1.48, hot, 0.52);
    for (let j = 0; j < 4; j++) e.flame(x + spread(0.69), y + 0.27, z + spread(0.69), at + rand(0.17), 0.59 * k);
    return { time: at, origin: p };
  }
  o.salvo.push({ center: c, time: t, neighbors: 0 });
}

export function rocket(o, c, t, i) {
  if (o.salvo) {
    const nearby = secondary(o, c, t);
    if (nearby) return nearby;
  }
  const { e, k, from, duration, count, detail } = o;
  const r = 0.95 * k * (count > 12 ? 0.79 : 1);
  flight(e, 'rocket', from, c, t - duration, duration, r, 0.31 + rand(0.11), spread(3.83), Math.min(1, 17 / count));
  e.blast(c.x, c.y, c.z, t, r, detail, count <= 10 || (o.salvo?.length ?? i) % 3 === 0);
  if (i < 5) e.shake(t, 0.46, 0.54);
}
