import { ring, star, glow, link, ice } from './particles.js';
import { frost } from './traces.js';
import { gold, cold, arcane, hot, frostMist, rand, spread } from './bursts.js';

const pale = [1.26, 1.11, 0.76];

export function shimmer(e, points, vanish) {
  const color = vanish ? cold : gold;
  for (const { x, y, z } of points) {
    e.lamp(x, y + 0.83, z, 0, 1, 2.92, color, 0.52);
    e.emit(ring, x, y + 0.1, z, 0, 0.89, 0.41, 1.29, color, 0.34, 1, 0, vanish ? 1.9 : 0.21);
    for (let i = 0; i < 23; i++) {
      const a = rand(6.283),
        r = 0.19 + rand(0.46);
      e.emit(
        i % 2 ? star : glow,
        x + Math.sin(a) * r,
        y + (vanish ? rand(1.85) : 0.12),
        z + Math.cos(a) * r,
        rand(0.38),
        0.43 + rand(0.18),
        vanish ? 0.23 : 0.13,
        0.023,
        color,
        0.94,
        1,
        0,
        vanish ? 0.41 : 1.53,
        0,
        0,
        0,
        1,
      );
    }
  }
}

function emit(e, kind, { x, y, z }, t, phase, index) {
  const u = Math.cos(phase),
    v = Math.sin(phase);
  switch (kind) {
    case 'shield':
      e.emit(ring, x, y + 0.34 + 0.22 * v, z, t, 0.46, 0.94, 0.96, gold, 0.51, 1, 0, 0.19, 0, 0, 0, 1, phase / 6.283);
      e.emit(
        star,
        x + u * 0.76,
        y + 0.52 + 0.34 * v,
        z + v * 0.76,
        t,
        0.67,
        0.15,
        0.03,
        gold,
        1,
        1,
        -v * 0.58,
        0.12,
        u * 0.58,
      );
      break;
    case 'bound':
      e.emit(link, x, y + 0.78, z, t, 0.45, 0.83, 0.83, arcane, 0.9, 1, 0, 0, 0, 0, 0, 0.72, phase / 6.283);
      e.emit(link, x, y + 0.66, z, t, 0.45, 0.87, 0.87, arcane, 0.71, 1, 0, 0, 0, 0, 0, -0.72, -phase / 6.283);
      break;
    case 'frozen':
      e.mark(frost, x, y, z, t, 0.91, 1.13, cold, 0.58);
      e.emit(ice, x + u * 0.52, y + 0.12, z + v * 0.52, t, 1, 0.073, 0.008, cold, 0.94, 0.44, 0, 0.74, 0, 2.6);
      if (index % 4 === 0) e.mist(x, y + 1.58, z, t, 0.41, frostMist, 0.49, 0.85, 0.35);
      break;
    case 'blinded':
      e.emit(glow, x + 0.39 * u, y + 1.59, z + 0.39 * v, t, 0.47, 0.34, 0.22, pale, 0.39);
      e.emit(star, x + 0.39 * u, y + 1.61, z + 0.39 * v, t, 0.57, 0.18, 0.04, gold, 0.72);
      e.emit(glow, x - 0.39 * u, y + 1.59, z - 0.39 * v, t, 0.47, 0.29, 0.23, pale, 0.32);
      break;
    case 'burning':
      e.flame(x + spread(0.38), y + rand(0.64), z + spread(0.38), t, 0.42 + rand(0.24));
      e.sparks(x, y + 0.68, z, t, 2, hot, 0.39);
      if (index % 3 === 0) e.mist(x, y + 1.05, z, t, 0.61, undefined, 0.27, 0.96);
      break;
  }
  if (index % 3 === 0) {
    const color = kind === 'burning' ? hot : kind === 'bound' ? arcane : kind === 'frozen' ? cold : gold;
    e.lamp(x, y + 0.85, z, t, 0.86, 2.76, color, 0.39, 0.26);
  }
}

export function updateAuras(e, list) {
  for (const a of list) {
    a.next = Math.max(a.next, e.time - 1);
    while (a.next <= e.time) {
      for (let i = 0; i < a.points.length; i++) {
        emit(e, a.kind, a.points[i], a.next - e.time, a.next * 1.32 + i, a.index);
      }
      a.index++;
      a.next += a.kind === 'burning' ? 0.091 : 0.195;
    }
  }
}

export function aura(e, list, kind, points) {
  const a = { kind, points, next: e.time, index: 0 };
  list.add(a);
  return {
    /** Change the figure origins, in metres. */
    move(points) {
      a.points = points;
    },
    /** Stop emission and let the remaining wisps fade out. */
    end() {
      list.delete(a);
    },
  };
}
