import { Vector3 } from 'three';
import { flight } from './shots.js';
import { rain, thunder, freeze, bind } from './weather.js';
import { blessing, blind, inscription } from './rituals.js';
import { impact, rocket, fireground, ray } from './flames.js';
import { glow, star } from './particles.js';
import { trap } from './traces.js';
import { gold, arcane, cold, hot, spread, rand, poison } from './bursts.js';

// Cell effect, base time before control returns, throw impulse, harm (scene/wounds.js), incoming trail.
const spells = [
  [rain, 2.12, 0.22, 'frost'],
  [blessing, 1.61, 0, null],
  [impact, 1.84, 0.79, 'burn', 'flame'],
  [thunder, 1.88, 0.64, 'shock'],
  [fireground, 2.06, 0.46, 'burn'],
  [ray, 1.92, 0.36, 'burn'],
  [rocket, 2.13, 0.66, 'blast'],
  [blind, 1.37, 0, null],
  [freeze, 1.75, 0.08, 'frost', 'freeze'],
  [blessing, 1.89, 0, null],
  [fireground, 2.12, 0.21, 'burn'],
  [blessing, 1.64, 0, null],
  [impact, 1.43, 0.45, 'pierce', 'magic'],
  [inscription, 1.51, 0, null],
  [bind, 1.61, 0, null],
  [rain, 2.07, 0.11, 'acid'],
  [inscription, 1.72, 0, null],
  [impact, 2.18, 0.97, 'blast', 'large'],
];

const HOT = ['burn', 'blast'];

function strikeTime(o, c, i) {
  const { id, count, from, to, duration, ux, uz } = o;
  const q = i / Math.max(1, count - 1);
  const dist = Math.hypot(c.x - to.x, c.z - to.z);
  const radial = Math.min(0.44, dist * 0.056);
  switch (id) {
    case 0:
    case 15:
      return 0.69 + q * 0.25;
    case 1:
    case 9:
    case 11:
      return 0.43 + q * 0.59;
    case 3:
      return 0.12 + q * 1.14;
    case 4: {
      const along = (c.x - from.x) * ux + (c.z - from.z) * uz;
      return Math.min(1.46, Math.max(0.12, 0.78 + (along - o.distance) * 0.096));
    }
    case 5:
      return 0.13 + (1.2 * i) / count;
    case 6:
      return duration + q * 0.91;
    case 7:
      return 0.095;
    case 10:
      return 0.18 + radial;
    case 13:
    case 16:
      return 0.37 + q * 0.11;
    case 14:
      return 0.32 + q * 0.19;
    default:
      return duration + radial;
  }
}

function launch(o, trail) {
  const { e, id, k, from, to, duration } = o;
  const target = new Vector3(to.x, to.y + (id === 12 ? 1 : 0.59), to.z);
  if (trail)
    flight(
      e,
      trail,
      from,
      target,
      0,
      duration,
      (id === 17 ? 1.94 : 1.23) * k,
      id === 17 ? 0.39 : id === 12 ? 0.055 : 0.097,
      id === 12 ? spread(3) : 0,
    );
  const color =
    id === 15
      ? poison
      : id >= 12 && id <= 14
        ? arcane
        : id === 8 || id === 0 || id === 3 || id === 16
          ? cold
          : HOT.includes(spells[id][3])
            ? hot
            : gold;
  e.mark(trap, from.x, e.top(from.x, from.z), from.z, 0, 0.94, 1.66, color, 0.38);
  if (id !== 9 && id !== 13 && id !== 16) {
    const radius = Math.min(5.6, 1.81 * Math.sqrt(o.count));
    e.mark(trap, to.x, to.y, to.z, 0.035, 0.72, radius, color, 0.19);
  }
  for (let i = 0; i < 16; i++) {
    const a = rand(6.283),
      u = Math.cos(a) * 0.61,
      v = Math.sin(a) * 0.61;
    e.emit(
      star,
      from.x + u,
      from.y + spread(0.34),
      from.z + v,
      rand(0.1),
      0.26,
      0.12,
      0.021,
      color,
      0.82,
      1,
      -u * 3.9,
      0,
      -v * 3.9,
    );
  }
  e.emit(glow, from.x, from.y, from.z, 0, 0.34, 0.31, 0.87, color, 0.79);
  e.lamp(from.x, from.y, from.z, 0, 0.32, 3.2, color, 0.69);
}

export function cast(e, id, { strength = 1, from, to, cells = [to], hit }) {
  const [show, base, impulse, harm, trail] = spells[id];
  const level = Math.min(4, Math.max(1, strength)) - 1;
  const k = 1 + level * 0.135,
    count = cells.length;
  const distance = Math.hypot(to.x - from.x, to.z - from.z);
  const duration = Math.min(id === 17 ? 1.17 : 0.87, Math.max(0.32, distance / (id === 17 ? 17 : 27)));
  const ux = (to.x - from.x) / (distance || 1),
    uz = (to.z - from.z) / (distance || 1);
  const detail = Math.min(1, Math.sqrt(17 / Math.max(1, count)));
  const o = { e, id, k, count, detail, from, to, duration, distance, ux, uz };
  if (id === 6 && count > 16) o.salvo = [];
  const events = [];
  launch(o, trail);
  for (let i = 0; i < count; i++) {
    const c = cells[i],
      t = strikeTime(o, c, i);
    const splash = show(o, c, t, i);
    const origin = splash?.origin ?? (id === 2 || id === 10 || id === 17 ? to : from);
    const how = { from: impulse ? new Vector3().copy(origin) : null, throws: Math.min(1, impulse * k), harm };
    events.push({ at: e.time + (splash?.time ?? t), i, how });
  }
  if (id === 6 && count) {
    const total = 5 + level * 2;
    for (let i = count; i < total; i++) {
      const c = cells[i % count];
      const p = new Vector3(c.x + spread(1.41), c.y, c.z + spread(1.41));
      rocket(o, p, duration + (i * 0.94) / total, i);
    }
  }
  events.sort((a, b) => a.at - b.at);
  const end = e.time + base + level * 0.12;
  return { events, hit, next: 0, end };
}
