import { bolt, ice, spark, star, glow, link } from './particles.js';
import { frost, scorch, stain, wave } from './traces.js';
import { cold, frostMist, poison, arcane, rand, spread } from './bursts.js';

const flash = [5.2, 6.8, 11],
  moss = [0.074, 0.132, 0.021],
  haze = [0.31, 0.49, 0.089],
  ink = [0.067, 0.016, 0.09];

function fork(e, x, y, z, t, height, width, dx, dz, n, branch) {
  let px = x,
    py = y,
    pz = z;
  for (let i = 1; i <= n; i++) {
    const k = i / n;
    const jitter = Math.min(1, Math.abs(height) * 0.073) * Math.min(1, i * 0.36);
    const u = x + dx * k + spread(jitter),
      v = z + dz * k + spread(jitter),
      h = y + height * k;
    e.emit(bolt, px, py, pz, t, 0.37, width, width * 0.46, flash, 1, 1, u - px, h - py, v - pz);
    if (branch && i >= 3 && i < n && rand() < 0.26)
      fork(e, u, h, v, t, -height * 0.21, width * 0.41, spread(3), spread(3), 5, false);
    px = u;
    py = h;
    pz = v;
  }
}

export function thunder(o, c, t, i) {
  const { e, k, count } = o,
    { x, y, z } = c;
  const h = e.closed ? 5.4 : 32;
  const width = (count > 12 ? 0.18 : 0.37) * k;
  fork(e, x, y + 0.06, z, t, h, width, spread(h * 0.21), spread(h * 0.21), e.closed ? 13 : 36, true);
  if (count < 11) fork(e, x, y + 0.06, z, t + 0.076, h, width * 0.46, spread(h * 0.12), spread(h * 0.12), 13, false);
  e.emit(glow, x, y + 0.65, z, t, 0.29, 1.04, 2.22, flash, 0.58);
  e.lamp(x, y + 1.66, z, t, 0.37, count > 8 ? 5.6 : 16, flash, 1, 0.63);
  e.mark(scorch, x, y, z, t, 8, 1.49 * k);
  if (count < 9 || i % 8 === 0) e.mark(wave, x, y, z, t, 0.58, 3.39, cold, 0.49);
  e.sparks(x, y + 0.18, z, t, 19 * k, flash, 0.93);
  e.dirt(x, y, z, t, 8, 0.72);
  e.mist(x, y + 0.1, z, t, 1.21);
  if (i < 6) e.shake(t, 0.59, i ? 0.56 : 1.27);
}

export function rain(o, c, t) {
  const { e, k, id, detail } = o,
    { x, y, z } = c;
  const hail = id === 0,
    color = hail ? cold : poison;
  const n = Math.ceil(54 * detail * k),
    h = e.closed ? 4.8 : hail ? 14 : 12;
  e.mark(hail ? frost : stain, x, y, z, t, 9, 2.68, moss, hail ? 0.75 : 0.91);
  e.lamp(x, y + 1.14, z, t, 2.21, 4.3, color, 0.29, 0.28);
  for (let i = 0; i < n; i++) {
    const u = x + spread(1.91),
      w = z + spread(1.91);
    const v = (hail ? 26 : 18) + rand(5),
      life = h / v;
    const lands = t + (i ? rand(1.15 * k) : 0);
    const drift = hail ? 0.19 : 0.04;
    e.emit(
      hail ? ice : spark,
      u - drift * h,
      y + h,
      w - 0.04 * h,
      lands - life,
      life,
      0.041,
      0.035,
      color,
      0.85,
      0.46,
      drift * v,
      -v,
      0.04 * v,
    );
    if (i % 4 === 0) {
      e.mist(
        u,
        y + 0.23,
        w,
        lands,
        hail ? 0.48 : 1.16,
        hail ? frostMist : haze,
        hail ? 0.37 : 0.26,
        hail ? 0.64 : 1.56,
        0.31,
      );
      if (hail)
        e.emit(
          ice,
          u,
          y + 0.05,
          w,
          lands,
          0.39,
          0.048,
          0.017,
          cold,
          1,
          0.4,
          spread(2),
          2 + rand(1.8),
          spread(2),
          0,
          -14,
        );
    }
  }
}
export function freeze(o, c, t, i) {
  const { e, k, detail } = o,
    { x, y, z } = c;
  const radius = o.count > 9 ? 2.19 * k : 2.67 * k;
  e.mark(frost, x, y, z, t, 14, radius);
  if (!i) {
    const p = o.to;
    e.mark(wave, p.x, p.y, p.z, o.duration, 0.81, Math.min(11, 2.52 * k * Math.sqrt(o.count)), cold, 0.46);
  }
  e.lamp(x, y + 1, z, t, 0.86, 4.25, cold, 0.86);
  for (let i = 0; i < 14 * detail * k; i++) {
    const u = x + spread(1.59),
      w = z + spread(1.59);
    e.mist(u, y + 0.27, w, t, 0.98, frostMist, 0.16, 0.91 + rand(), 0.68);
    e.emit(star, u, y + rand(2), w, t + rand(1.16), 1.35, 0.26, 0.05, cold);
    e.emit(
      ice,
      u,
      y + 0.05,
      w,
      t + rand(0.25),
      0.87,
      0.081,
      0.006,
      cold,
      0.84,
      0.48,
      spread(0.62),
      1.18 + rand(1.23),
      spread(0.62),
      2.5,
    );
  }
}
export function bind(o, c, t) {
  const { e, k, detail } = o,
    { x, y, z } = c;
  e.mark(stain, x, y, z, t, 6, 2.28, ink);
  e.lamp(x, y + 1, z, t, 1.72, 4.56, arcane, 0.68, 0.49);
  for (let j = 0; j < 3; j++) {
    e.emit(link, x, y + 0.39 * j + 0.1, z, t, 1.42 * k, 1.8, 0.87, arcane, 0.94, 1, 0, 0.24, 0, 0, 0, j % 2 ? -1 : 1);
  }
  for (let i = 0; i < 11 * k * detail; i++) {
    let u = x + spread(1.4),
      h = y + rand(1.66),
      w = z + spread(1.4);
    const at = t + rand(1.18);
    e.mist(u, y + 0.1, w, at, 1.03, ink, 0.41, 1.28, 0.43);
    for (let j = 0; j < 6; j++) {
      const dx = spread(0.49),
        dy = spread(0.41),
        dz = spread(0.49);
      e.emit(bolt, u, h, w, at, 0.21, 0.164, 0.042, arcane, 1, 1, dx, dy, dz);
      u += dx;
      h += dy;
      w += dz;
    }
  }
}
