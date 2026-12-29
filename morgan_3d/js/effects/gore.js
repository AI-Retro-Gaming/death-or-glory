import { foam, gore, smoke, spark, splat } from './particles.js';
import { ash, cold, frostMist, hot, poison, rand, spread } from './bursts.js';
import { scorch } from './traces.js';

/**
 * What comes out of those who are struck. Everybody has something else in him (`blood` in data/looks.json): most of them
 * blood, the undead and vermin a dark one; bones and stone break, what burns throws embers, shades smoke.
 */
const FLOWS = {
  red: { ink: [0.075, 0.0024, 0.0018], mist: [0.075, 0.005, 0.004], flesh: [0.17, 0.018, 0.013] },
  dark: { ink: [0.015, 0.0055, 0.0045], mist: [0.022, 0.013, 0.011], flesh: [0.05, 0.022, 0.018] },
};
const CHIPS = { bone: [0.42, 0.35, 0.24], stone: [0.26, 0.24, 0.22] };
const SHADOW = [0.012, 0.011, 0.016];
const FALLS = 9.8;
/** Seconds a stain is seen, and in which a pool spreads. */
const STAYS = 300;
/** To so many sides flies what bursts. */
const SIDES = 5;
const SPREADS = 4.5;

/** Seconds until something thrown upwards from so high comes down. */
const airtime = (up, height) => (up + Math.sqrt(up * up + 2 * FALLS * Math.max(0, height))) / FALLS;

/** One drop flies its way; the larger ones are seen where they come down. */
function drop(e, { ink }, { x, y, z }, [dx, dy, dz], t, r) {
  const seconds = airtime(dy, y - e.top(x, z));
  e.emit(gore, x, y, z, t, seconds * 1.7, r, r * 0.8, ink, 1, 0, dx, dy, dz, 0, -FALLS, spread(4));
  if (r < 0.014) return;
  const flung = [dx * 0.12, dz * 0.12];
  spill(e, ink, x + dx * seconds, z + dz * seconds, t + seconds, 0.02 + r * 3.2 * (0.5 + rand()), { flung });
}

/** What comes down together: a large splash, drawn out the way it flew. */
function gush(e, { ink }, { x, y, z }, angle, far, t, r) {
  const [dx, dz] = [Math.sin(angle), Math.cos(angle)];
  const long = 0.2 + rand(0.9);
  spill(e, ink, x + dx * far, z + dz * far, t + airtime(1, y - e.top(x, z)), r, { flung: [dx * long, dz * long] });
}

/** Blood on the ground, or a cloud of it in the water. */
function spill(e, ink, x, z, t, r, { flung = [0, 0], spreads = 0 } = {}) {
  const [y, floor] = [e.top(x, z), e.floor(x, z)];
  if (y >= e.water || y > floor + 0.2) return e.stain(x, y, z, t, STAYS, r, ink, flung, spreads);
  const cloud = ink.map((c) => c * 1.6);
  e.emit(foam, x, e.water + 0.05, z, t, 5, r, r * 3.2, cloud, 0.6, 0, spread(0.1), 0, spread(0.1), 0.2, 0, spread(0.3));
}

/** Blood leaves a wound: mostly the way the blow went, in drops of all sizes and a fine mist. */
function spray(e, flow, point, way, much, t) {
  const turn = Math.atan2(way.x, way.z);
  const isAimed = !!(way.x || way.z);
  const count = Math.round(2 + 62 * much);
  for (let i = 0; i < count; i++) {
    const angle = isAimed ? turn + spread(0.75) : rand(6.283);
    const speed = (0.5 + rand(3.4)) * (0.55 + 0.4 * much);
    const up = (0.4 + rand(3.2)) * (0.6 + 0.35 * much);
    const r = 0.006 + 0.022 * rand() ** 3 * (0.8 + 0.5 * much);
    drop(e, flow, point, [Math.sin(angle) * speed, up, Math.cos(angle) * speed], t + rand(0.05), r);
  }
  for (let i = 0; i < Math.round(0.7 + 1.8 * much); i++) {
    const angle = isAimed ? turn + spread(0.6) : rand(6.283);
    gush(
      e,
      flow,
      point,
      angle,
      0.25 + rand(1.3) * (0.4 + 0.6 * much),
      t,
      (0.16 + 0.34 * rand() ** 2) * (0.6 + 0.6 * much),
    );
  }
  const { x, y, z } = point;
  for (let i = 0; i < Math.round(4 * much); i++) {
    const size = (0.24 + rand(0.3)) * (0.6 + 0.5 * much);
    const speed = rand(2.6);
    e.emit(splat, x, y, z, t + rand(0.04), 0.24 + rand(0.2), size * 0.3, size, flow.ink, 0.95, 0, way.x * speed + spread(0.5), rand(1.3), way.z * speed + spread(0.5), 1.6, -4, spread(1.5)); // prettier-ignore
  }
  for (let i = 0; i < Math.round(0.4 + 2 * much); i++) {
    const size = (0.28 + rand(0.24)) * (0.7 + 0.4 * much);
    e.emit(smoke, x, y, z, t, 0.3 + rand(0.25), size * 0.3, size, flow.mist, 0.4, 0, way.x * 1.7 + spread(0.7), 0.3 + rand(0.7), way.z * 1.7 + spread(0.7), 2.4, -1.2, spread(2)); // prettier-ignore
  }
}

/** What has no blood breaks, glows or smokes. */
function crumble(e, blood, point, much, t) {
  const { x, y, z } = point;
  if (CHIPS[blood]) {
    e.chips(x, y, z, t, Math.round(4 + 14 * much), 0.5 + 0.4 * much, CHIPS[blood]);
    e.mist(x, y, z, t, 0.4 + 0.5 * much, CHIPS[blood], 0.3, 0.8, 0.3);
  } else if (blood === 'fire') {
    e.sparks(x, y, z, t, Math.round(8 + 22 * much), hot, 0.5 + 0.3 * much);
    for (let i = 0; i < 3 * much; i++) e.flame(x + spread(0.2), y + spread(0.3), z + spread(0.2), t, 0.5 * much);
  } else if (blood === 'shade') {
    for (let i = 0; i < 2 + 5 * much; i++)
      e.mist(x, y + spread(0.4), z, t + rand(0.1), 0.6 + 0.5 * much, SHADOW, 0.7, 1.1, 0.5);
  }
}

/** Somebody loses blood. `way`: { x, z }, where the blow drove it, of the length 1 or 0; much: 1 for a bad wound. */
export function bleed(e, blood, point, { way = { x: 0, z: 0 }, much = 0.5, t = 0 } = {}) {
  if (FLOWS[blood]) spray(e, FLOWS[blood], point, way, much, t);
  else crumble(e, blood, point, much, t);
}

/** A body bursts, or a part of it: flesh and blood fly to all sides. */
export function burst(e, blood, point, { much = 1, t = 0 } = {}) {
  const { x, y, z } = point;
  const start = rand(6.283);
  for (let i = 0; i < SIDES; i++) {
    const angle = start + (i / SIDES) * 6.283;
    bleed(e, blood, point, { way: { x: Math.sin(angle), z: Math.cos(angle) }, much: 0.6 * much, t });
  }
  if (FLOWS[blood]) e.chips(x, y, z, t, Math.round(26 * much), 0.6 + 0.35 * much, FLOWS[blood].flesh);
}

/** What is seen at a place of a body while something goes over it (scene/wounds.js); size: 1 for a man. */
const BREATHS = {
  flames(e, { x, y, z }, size) {
    for (let i = 0; i < 2; i++)
      e.flame(x + spread(0.1), y + spread(0.1), z + spread(0.1), rand(0.05), 0.44 * size, 0.42);
    if (rand() < 0.3) e.mist(x, y + 0.3, z, 0, 0.5 * size, ash, 0.3, 1.3);
    if (rand() < 0.3) e.sparks(x, y, z, 0, 2, hot, 0.35);
    if (rand() < 0.35) e.lamp(x, y, z, 0, 0.35, 2.6 * size, hot, 0.5, 0.3);
  },
  arcs(e, { x, y, z }, size) {
    e.sparks(x, y, z, 0, 5, cold, 0.4);
    e.lamp(x, y, z, 0, 0.09, 2.4 * size, cold, 0.8);
    if (rand() < 0.4) e.mist(x, y, z, 0, 0.45 * size, ash, 0.3, 1.1);
  },
  rime(e, { x, y, z }, size) {
    e.mist(x, y, z, 0, 0.45 * size, frostMist, 0.3, 0.9, -0.2);
    e.chips(x, y, z, 0, 2, 0.3, frostMist);
  },
  fumes(e, { x, y, z }, size) {
    e.mist(x, y, z, 0, 0.45 * size, poison, 0.22, 1.2, 0.7);
    e.emit(spark, x, y, z, 0, 0.4, 0.05 * size, 0.012, poison, 0.6, 0.3, spread(0.3), 0.3, spread(0.3), 0, -6);
  },
  smoke: (e, { x, y, z }, size) => e.mist(x, y, z, 0, 0.55 * size, ash, 0.24, 1.9, 0.8),
};
export const breathe = (e, kind, point, size) => BREATHS[kind](e, point, size);

/** A blow or a shot has struck a body. */
export function wound(e, point, { blood = null, way, heavy = false, t = 0 }) {
  if (FLOWS[blood]) {
    if (heavy) e.shake(t, 0.29, 0.23);
  } else e.blow(point, heavy, t, false);
  if (blood) bleed(e, blood, point, { way, much: heavy ? 1 : 0.5, t });
}

/** What is left on the ground under somebody who has fallen: r metres in the end. */
export function pool(e, blood, x, z, r) {
  if (FLOWS[blood]) spill(e, FLOWS[blood].ink, x, z, 0, r, { spreads: SPREADS });
  else if (blood === 'fire') e.mark(scorch, x, e.top(x, z), z, 0, 20, r * 1.3);
  else if (CHIPS[blood]) e.dust(x, z, 0, 5, 0.5);
}
