import { smoke, fire, spark, glow, debris, star } from './particles.js';
import { scorch, wave } from './traces.js';

export const rand = (limit = 1) => Math.random() * limit;
export const spread = (extent = 1) => (Math.random() * 2 - 1) * extent;
export const white = [1, 1, 1],
  hot = [6, 2.25, 0.41],
  gold = [3.7, 2.35, 0.69],
  cold = [1.38, 3.26, 5.2],
  arcane = [3.4, 1.18, 6.7],
  poison = [0.64, 1.69, 0.19],
  ash = [0.076, 0.062, 0.055],
  frostMist = [0.58, 0.77, 0.93];
const tan = [0.36, 0.28, 0.18],
  wood = [0.26, 0.13, 0.043],
  cloth = [0.24, 0.23, 0.2],
  metal = [8, 5.3, 2.45];

export class Bursts {
  constructor(particles, lights, traces, models, stains) {
    this.particles = particles;
    this.lights = lights;
    this.traces = traces;
    this.models = models;
    this.stains = stains;
  }

  time = 0;
  shocks = [];
  emit(
    kind,
    x,
    y,
    z,
    t,
    life,
    size,
    end,
    color,
    alpha = 1,
    own = 1,
    dx = 0,
    dy = 0,
    dz = 0,
    drag = 0,
    pull = 0,
    spin = 0,
  ) {
    this.particles.push(x, y, z, this.time + t, dx, dy, dz, life, size, end, drag, pull, color, kind, alpha, own, spin);
  }
  lamp(x, y, z, t, life, r, color, power = 1, flicker = 0, dx = 0, dy = 0, dz = 0, arc = 0, decay = 1.35, side = 0) {
    this.lights.push(x, y, z, this.time + t, dx, dy, dz, life, r, decay, arc, flicker, color, 0, power, 1, side);
  }
  mark(kind, x, y, z, t, life, r, color = white, alpha = 1) {
    this.traces.push(x, y, z, this.time + t, 0, 0, 0, life, r, 0, 0, 0, color, kind, alpha);
  }
  /** Something is spilt on the ground: flung is its direction, longer than nothing when it is drawn out. */
  stain(x, y, z, t, life, r, color, [dx, dz] = [0, 0], spreads = 0) {
    this.stains.push(x, y, z, this.time + t, dx, 0, dz, life, r, spreads, 0, 0, color, 0);
  }
  shake(t, life, size) {
    this.shocks.push({ start: this.time + t, life, size });
  }
  mist(x, y, z, t, size, color = ash, alpha = 0.26, life = 1.5, up = 1.12) {
    this.emit(
      smoke,
      x,
      y,
      z,
      t,
      life,
      0.23 * size,
      size,
      color,
      alpha,
      color === ash ? 0.26 : 0,
      spread(0.47),
      up,
      spread(0.47),
      0.68,
      0.12,
      spread(0.68),
    );
  }
  flame(x, y, z, t, size, life = 0.58, dx = 0, dz = 0) {
    this.emit(
      fire,
      x,
      y,
      z,
      t,
      life,
      size * 0.37,
      size,
      white,
      0.86,
      0.69,
      dx + spread(0.38),
      1.1 + rand(1.32),
      dz + spread(0.38),
      1.2,
      1.28,
      spread(2),
    );
  }
  sparks(x, y, z, t, count, color = hot, power = 1) {
    for (let i = 0; i < count; i++) {
      const angle = rand(6.283),
        v = (1 + rand(5)) * power;
      this.emit(
        spark,
        x,
        y,
        z,
        t,
        0.29 + rand(0.65),
        0.033,
        0.009,
        color,
        1,
        1,
        Math.sin(angle) * v,
        (1 + rand(6)) * power,
        Math.cos(angle) * v,
        1.2,
        -9,
      );
    }
  }
  dirt(x, y, z, t, count, power) {
    for (let i = 0; i < count; i++) this.chips(x, y, z, t, 1, power, i % 3 ? wood : cloth);
  }
  /** Fragments of something that breaks. */
  chips(x, y, z, t, count, power, color, size = 1) {
    for (let i = 0; i < count; i++) {
      const angle = rand(6.283),
        v = (1 + rand(3.5)) * power;
      this.emit(
        debris,
        x,
        y,
        z,
        t,
        0.65 + rand(0.46),
        (0.044 + rand(0.075)) * size,
        0.032 * size,
        color,
        1,
        0,
        Math.sin(angle) * v,
        (2 + rand(5)) * power,
        Math.cos(angle) * v,
        0.32,
        -13,
        spread(11),
      );
    }
  }
  dust(x, z, t, count, size) {
    const y = this.top(x, z) + 0.12;
    for (let i = 0; i < count; i++) {
      const angle = rand(6.283),
        v = (1 + rand(2.5)) * size;
      this.emit(
        smoke,
        x + spread(0.18),
        y,
        z + spread(0.18),
        t,
        0.7 + rand(0.6),
        size * 0.4,
        size * (1.2 + rand(0.6)),
        tan,
        0.31,
        0,
        Math.sin(angle) * v,
        rand(size),
        Math.cos(angle) * v,
        2.6,
        0.15,
        spread(0.65),
      );
    }
  }
  blow({ x, y, z }, heavy, t, steel) {
    const k = heavy ? 1.5 : 1;
    if (steel) {
      this.emit(glow, x, y, z, t, 0.1, 0.08 * k, 0.26 * k, metal, 0.45);
      this.emit(star, x, y, z, t, 0.12, 0.16 * k, 0.4 * k, metal, 0.7);
      this.sparks(x, y, z, t, Math.round(9 * k), metal, 0.5 * k);
      this.lamp(x, y, z, t, 0.12, k * 1.8, metal, 0.25);
    } else {
      this.dirt(x, y, z, t, Math.round(8 * k), 0.79 * k);
      for (let i = 0; i < 4; i++) {
        const a = i * 1.571 + spread(0.3);
        const u = Math.sin(a),
          v = Math.cos(a);
        this.emit(
          smoke,
          x + u * 0.24,
          y + spread(0.15),
          z + v * 0.24,
          t,
          0.38 + rand(0.27),
          0.12,
          0.38 * k,
          tan,
          0.34,
          0,
          u * 1.8,
          rand(1.16),
          v * 1.8,
          2.9,
          0.14,
          spread(1.5),
        );
      }
      this.dust(x, z, t, 6, 0.44 * k);
    }
    if (heavy) this.shake(t, 0.29, 0.23);
  }
  blast(x, y, z, t, size, detail = 1, ripple = true) {
    const r = size;
    this.mark(scorch, x, y, z, t, 9, r * 1.69);
    if (ripple) this.mark(wave, x, y, z, t, 0.67, r * 2.5, hot, 0.32);
    this.lamp(x, y + 1, z, t, 0.83, r * (detail < 0.7 ? 4.25 : 6.4), hot, 1.05, 0.23);
    this.emit(glow, x, y + 0.68, z, t, 0.32, 0.72 * r, 2.5 * r, hot, 0.88);
    for (let i = 0; i < 24 * detail; i++) {
      const a = rand(6.283),
        v = r * (1.3 + rand(3.4));
      this.emit(
        fire,
        x,
        y + 0.49,
        z,
        t + rand(0.075),
        0.42 + rand(0.46),
        r * 0.21,
        r * (0.46 + rand(0.38)),
        white,
        0.78,
        0.6,
        Math.sin(a) * v,
        1.4 + rand(v),
        Math.cos(a) * v,
        3.9,
        1.4,
        spread(2),
      );
      if (i % 3 === 0)
        this.mist(
          x + spread(r * 0.59),
          y + 0.6,
          z + spread(r * 0.59),
          t + 0.15 + rand(0.25),
          r * 1.36,
          ash,
          0.29,
          1.68 + rand(),
          1.67,
        );
    }
    this.dirt(x, y + 0.1, z, t, 14 * detail, 0.81 * Math.sqrt(r));
    this.sparks(x, y + 0.4, z, t, 34 * detail, hot, 1.12 * Math.sqrt(r));
  }
}
