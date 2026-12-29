import { column, ring, star, glow, spark } from './particles.js';
import { dial, heal, trap, wave } from './traces.js';
import { arcane, gold, rand, spread } from './bursts.js';

const ivory = [5.9, 5.35, 3.86],
  silver = [1.76, 2.06, 2.32],
  shaft = [2.04, 1.42, 0.61];

export function blessing(o, c, t) {
  const { e, k, id, detail } = o,
    { x, y, z } = c;
  const shield = id === 11;
  const start = t - 0.32;
  e.mark(heal, x, y, z, start, 2.13, 2.28, gold, 0.92);
  e.lamp(x, y + 1.24, z, start, 1.8, 5.39, gold, 0.84);
  if (shield) {
    for (let i = 0; i < 3; i++)
      e.emit(ring, x, y + 0.24, z, start + i * 0.29, 1.31, 1.85, 2.12, gold, 0.72, 1, 0, 1.18, 0, 0, 0, 0.97);
  } else {
    for (let i = 0; i < 4; i++)
      e.emit(
        column,
        x + spread(1.22),
        y,
        z + spread(1.22),
        start + rand(0.41),
        1.29,
        0.32,
        0.13,
        shaft,
        0.31,
        1,
        0,
        3 + rand(2),
        0,
      );
  }
  for (let i = 0; i < 51 * detail * k; i++) {
    const a = rand(6.283),
      r = shield ? 1.57 : 0.17 + rand(1.41),
      u = Math.sin(a),
      v = Math.cos(a);
    e.emit(
      i % 2 ? star : glow,
      x + u * r,
      y + rand(shield ? 2 : 0.35),
      z + v * r,
      start + rand(1.14 * k),
      0.74 + rand(0.63),
      0.11 + rand(0.14),
      0.024,
      gold,
      0.92,
      1,
      shield ? v * 1.7 : 0,
      shield ? 0.12 : 1 + rand(1.42),
      shield ? -u * 1.7 : 0,
    );
  }
}

export function blind(o, c, t, i) {
  const { e, k, count, to } = o,
    { x, y, z } = c;
  if (!i) {
    e.emit(glow, to.x, to.y + 2.44, to.z, t, 0.43, 1.65, 4.35 * k, ivory, 0.73);
    e.emit(star, to.x, to.y + 2.44, to.z, t, 0.55, 3.41, 5.31 * k, ivory, 1, 1, 0, 0, 0, 0, 0, 0.46);
    e.lamp(to.x, to.y + 2.44, to.z, t, 0.74, 19, ivory, 1.61);
    e.mark(wave, to.x, to.y, to.z, t, 0.73, 6.8 * k, ivory, 0.36);
  }
  for (let j = 0; j < Math.max(5, (43 * k) / count); j++) {
    e.emit(
      star,
      x + spread(1.74),
      y + 0.91 + rand(1.76),
      z + spread(1.74),
      t + rand(0.69),
      1.17,
      0.24,
      0.03,
      ivory,
      0.94,
      1,
      0,
      0.29,
    );
  }
}

export function inscription(o, c, t, i) {
  const { e, k, id, count, to, detail } = o,
    { x, y, z } = c;
  const time = id === 16,
    color = time ? silver : arcane;
  if (!time || !i) {
    const p = time ? to : c;
    const r = time ? Math.min(9, (2.52 + Math.sqrt(count)) * k) : 1.94;
    e.mark(time ? dial : trap, p.x, p.y, p.z, t - 0.28, time ? 2.38 : 4.76, r, color);
    e.mark(wave, p.x, p.y, p.z, t, 0.71, r * 1.18, color, 0.58);
  }
  e.lamp(x, y + 0.61, z, t - 0.19, 1.96, 4.3, color, 0.8);
  for (let j = 0; j < 27 * k * detail; j++) {
    const a = rand(6.283),
      u = Math.sin(a),
      v = Math.cos(a),
      r = time ? rand(1.92) : 1.67;
    const h = time ? rand(2.62) : 0.13;
    e.emit(
      time ? star : spark,
      x + r * u,
      y + h,
      z + r * v,
      t - 0.22 + rand(0.36),
      time ? 1.73 : 1.13,
      0.115,
      0.024,
      color,
      0.9,
      1,
      0,
      time ? 0.97 : 1.63,
      0,
      time ? 8 : 0.42,
    );
  }
}
