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
/**
 * What bursts flies to so many sides, to each a part of what comes out of a wound as bad: of blood less than of splinters
 * and embers, and less far than what a blow drives out.
 */
const BURST = { sides: 5, blood: 0.3, others: 0.6, reach: 0.45 };
const SPREADS = 4.5;
/**
 * How large it is, radii in metres, from the smallest to the largest: a drop, a splash on the ground, and what bursts out
 * of a wound, as a splash and as a fine mist. A bad wound has more of it than a light one, and larger.
 */
const SIZES = { drop: [0.005, 0.019], splash: [0.07, 0.21], burst: [0.1, 0.22], mist: [0.13, 0.24] };
/** From this radius on one sees where a drop comes down. */
const SEEN = 0.01;
/** Lumps of flesh, as a part of the splinters of other things. */
const LUMP = 0.55;

/** One of these sizes, the larger ones the rarer the higher `rare` is. */
const sized = ([least, most], rare = 1) => least + (most - least) * rand() ** rare;

/** Seconds until something thrown upwards from so high comes down. */
const airtime = (up, height) => (up + Math.sqrt(up * up + 2 * FALLS * Math.max(0, height))) / FALLS;

/** One drop flies its way; the larger ones are seen where they come down. */
function drop(e, { ink }, { x, y, z }, [dx, dy, dz], t, r) {
  const seconds = airtime(dy, y - e.top(x, z));
  e.emit(gore, x, y, z, t, seconds * 1.7, r, r * 0.8, ink, 1, 0, dx, dy, dz, 0, -FALLS, spread(4));
  if (r < SEEN) return;
  const flung = [dx * 0.12, dz * 0.12];
  spill(e, ink, x + dx * seconds, z + dz * seconds, t + seconds, 0.012 + r * 2.8 * (0.5 + rand()), { flung });
}

/** What comes down together: a large splash, drawn out the way it flew. */
function gush(e, { ink }, { x, y, z }, angle, far, t, r) {
  const [dx, dz] = [Math.sin(angle), Math.cos(angle)];
  const long = 0.15 + rand(0.5);
  spill(e, ink, x + dx * far, z + dz * far, t + airtime(1, y - e.top(x, z)), r, { flung: [dx * long, dz * long] });
}

/** Blood on the ground, or a cloud of it in the water. */
function spill(e, ink, x, z, t, r, { flung = [0, 0], spreads = 0 } = {}) {
  const [y, floor] = [e.top(x, z), e.floor(x, z)];
  if (y >= e.water || y > floor + 0.2) return e.stain(x, y, z, t, STAYS, r, ink, flung, spreads);
  const cloud = ink.map((c) => c * 1.6);
  e.emit(foam, x, e.water + 0.05, z, t, 5, r, r * 3.2, cloud, 0.6, 0, spread(0.1), 0, spread(0.1), 0.2, 0, spread(0.3));
}

/**
 * Blood leaves a wound: mostly the way the blow went, in drops of all sizes and a fine mist. `reach`: how far it comes, 1
 * after a blow.
 */
function spray(e, flow, point, { way, much, t, reach }) {
  const turn = Math.atan2(way.x, way.z);
  const isAimed = !!(way.x || way.z);
  const count = Math.round(2 + 40 * much);
  for (let i = 0; i < count; i++) {
    const angle = isAimed ? turn + spread(0.75) : rand(6.283);
    const speed = (0.4 + rand(2.2)) * (0.6 + 0.3 * much) * reach;
    const up = (0.3 + rand(2)) * (0.65 + 0.25 * much);
    const r = sized(SIZES.drop, 3) * (0.85 + 0.25 * much);
    drop(e, flow, point, [Math.sin(angle) * speed, up, Math.cos(angle) * speed], t + rand(0.05), r);
  }
  for (let i = 0; i < Math.round(0.7 + 1.8 * much); i++) {
    const angle = isAimed ? turn + spread(0.6) : rand(6.283);
    const far = (0.2 + rand(0.8) * (0.4 + 0.6 * much)) * reach;
    gush(e, flow, point, angle, far, t, sized(SIZES.splash, 2) * (0.75 + 0.35 * much));
  }
  const { x, y, z } = point;
  for (let i = 0; i < Math.round(4 * much); i++) {
    const size = sized(SIZES.burst) * (0.75 + 0.3 * much);
    const speed = rand(1.7) * reach;
    e.emit(splat, x, y, z, t + rand(0.04), 0.24 + rand(0.2), size * 0.3, size, flow.ink, 0.95, 0, way.x * speed + spread(0.5), rand(0.9), way.z * speed + spread(0.5), 1.6, -4, spread(1.5)); // prettier-ignore
  }
  for (let i = 0; i < Math.round(0.4 + 2 * much); i++) {
    const size = sized(SIZES.mist) * (0.8 + 0.25 * much);
    const speed = 1.1 * reach;
    e.emit(smoke, x, y, z, t, 0.3 + rand(0.25), size * 0.3, size, flow.mist, 0.4, 0, way.x * speed + spread(0.5), 0.2 + rand(0.5), way.z * speed + spread(0.5), 2.4, -1.2, spread(2)); // prettier-ignore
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

/**
 * Somebody loses blood. `way`: { x, z }, where the blow drove it, of the length 1 or 0; much: 1 for a bad wound; reach: 1
 * for as far as a blow drives it.
 */
export function bleed(e, blood, point, { way = { x: 0, z: 0 }, much = 0.5, t = 0, reach = 1 } = {}) {
  if (FLOWS[blood]) spray(e, FLOWS[blood], point, { way, much, t, reach });
  else crumble(e, blood, point, much, t);
}

/** A body bursts, or a part of it: flesh and blood fly to all sides. */
export function burst(e, blood, point, { much = 1, t = 0 } = {}) {
  const { x, y, z } = point;
  const start = rand(6.283);
  const { sides, reach } = BURST;
  const part = (FLOWS[blood] ? BURST.blood : BURST.others) * much;
  for (let i = 0; i < sides; i++) {
    const angle = start + (i / sides) * 6.283;
    bleed(e, blood, point, { way: { x: Math.sin(angle), z: Math.cos(angle) }, much: part, t, reach });
  }
  if (FLOWS[blood]) e.chips(x, y, z, t, Math.round(26 * much), 0.45 + 0.25 * much, FLOWS[blood].flesh, LUMP);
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
