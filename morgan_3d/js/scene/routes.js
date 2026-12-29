import * as THREE from 'three';
import { eyeOf } from './flight.js';

const { radToDeg, clamp, lerp } = THREE.MathUtils;
/** Seconds of a flight over a land where nothing special is to be seen, and round the heroes where it is not known. */
const LONG = 10.5;
const SHORT = 6;
/** So far inside the borders of the land the flight begins, metres. */
const BORDER = 14;
/** The eye looks to the side of its way at most so far from north, degrees: it need not turn round at the end. */
const ASIDE = 105;
/** The eye goes round a place through so many degrees, in so many seconds. */
const SWEEP = 88;
const CIRCLING = 2.6;
/** So near it comes there, metres for each metre the place is wide, and to what stands around it. */
const NEARNESS = 3.2;
const NEAREST = 15;
const FARTHEST = 95;
const ROOM = 2.5;
/** Directions from which a place may be shown, the best first: figures look to the south; and how steeply, degrees. */
const SIDES = [0, -25, 25, -50, 50, -75, 75];
const TILTS = [19, 32];
/** What the next side and the next tilt cost against one more place from where it can be seen. */
const [ASIDE_COSTS, STEEP_COSTS] = [0.1, 0.8];
const PARTS = [-0.5, -0.35, -0.2, 0, 0.2, 0.35, 0.5];
/** Seconds of a way: at least, at most, and the metres of one second. */
const WAY = { least: 1.7, most: 3.8, pace: 42 };

/** Whether a way may lead from here to there, and how high the land is. */
/** @typedef {{ isClear: (from: THREE.Vector3, to: THREE.Vector3) => boolean, top: (x: number, z: number) => number }} Air */
/** A place worth a look: its middle and how far it reaches, metres. */
/**
 * @typedef {object} Place
 * @property {THREE.Vector3} target
 * @property {number} reach
 * @property {number} [seconds] so long the eye goes round it
 * @property {() => void} [reached] called when the eye is there
 * @property {() => void} [left] called when it goes on
 */

const place = (view, x, z, more) => ({ ...view, ...more, target: new THREE.Vector3(x, view.target.y, z) });
const flat = (a, b) => Math.hypot(a.x - b.x, a.z - b.z);
const time = (metres) => clamp(1.1 + metres / WAY.pace, WAY.least, WAY.most);

/** The views between which the eye goes round a place, from where most of it is to be seen; `yaw`: where it comes from. */
function round({ target, reach }, { isClear, top }, { yaw, lens }) {
  const view = { target, distance: clamp(reach * NEARNESS, NEAREST, FARTHEST), lens };
  const seen = (tilt, side) =>
    PARTS.filter((part) => {
      const eye = eyeOf({ ...view, tilt, yaw: side + part * SWEEP });
      eye.y = Math.max(eye.y, top(eye.x, eye.z) + ROOM);
      return isClear(eye, target);
    }).length;
  const choices = TILTS.flatMap((tilt, steep) =>
    SIDES.map((side, i) => ({ tilt, side, worth: seen(tilt, side) - i * ASIDE_COSTS - steep * STEEP_COSTS })),
  );
  const { tilt, side } = choices.reduce((a, b) => (b.worth > a.worth ? b : a));
  const ends = [-SWEEP / 2, SWEEP / 2].map((part) => ({ ...view, tilt, yaw: side + part }));
  return Math.abs(ends[0].yaw - yaw) < Math.abs(ends[1].yaw - yaw) ? ends : ends.reverse();
}

/** Between two places far from each other the eye sees more of the land. */
function between(a, b) {
  const metres = flat(a.target, b.target);
  const middle = (name) => (a[name] + b[name]) / 2;
  return {
    ...b,
    target: a.target.clone().lerp(b.target, 0.5),
    distance: Math.max(a.distance, b.distance, metres * 0.45),
    tilt: Math.max(middle('tilt'), 27),
    yaw: middle('yaw'),
  };
}

/** The way from the view it begins with round all places to the last view. */
function tour(first, places, last, air) {
  const keys = [{ at: 0, view: first }];
  const marks = [];
  const go = (view, seconds, room) => keys.push({ at: keys.at(-1).at + seconds, view, room });
  const travel = (view, room) => {
    const from = keys.at(-1).view;
    const seconds = time(flat(from.target, view.target));
    if (flat(from.target, view.target) > 50) {
      go(between(from, view), seconds / 2);
      go(view, seconds / 2, room);
    } else go(view, seconds, room);
  };
  for (const spot of places) {
    const [from, to] = round(spot, air, keys.at(-1).view);
    travel(from, ROOM);
    if (spot.reached) marks.push({ at: keys.at(-1).at - 0.3, happens: spot.reached });
    go(to, spot.seconds ?? CIRCLING, ROOM);
    if (spot.left) marks.push({ at: keys.at(-1).at, happens: spot.left });
  }
  travel(last);
  return { keys, marks };
}

/** Views at equal distances of time. */
const evenly = (views, seconds) => views.map((view, i) => ({ view, at: (seconds * i) / (views.length - 1) }));

/** From the corner furthest from the heroes over the middle of the land. */
function across(end, { width, depth }) {
  const { x, z } = end.target;
  const far = (value, size) => (value > size / 2 ? BORDER : size - BORDER);
  const from = { x: far(x, width), z: far(z, depth) };
  const middle = { x: lerp(from.x, x, 0.5), z: lerp(from.z, z, 0.42) };
  const ahead = radToDeg(Math.atan2(from.x - x, from.z - z)) - end.yaw;
  const yaw = clamp(ahead, -ASIDE, ASIDE);
  return [
    place(end, from.x, from.z, { distance: 58, tilt: 17, yaw: end.yaw + yaw }),
    place(end, middle.x, middle.z, { distance: 64, tilt: 19, yaw: end.yaw + yaw * 0.72 }),
    place(end, x, z, { distance: 50, tilt: 25, yaw: end.yaw + yaw * 0.22 }),
    end,
  ];
}

/** Round the heroes, from the ground up. */
const around = (end) => [
  { ...end, distance: 24, tilt: 15, yaw: end.yaw - 75 },
  { ...end, distance: 32, tilt: 24, yaw: end.yaw - 32 },
  end,
];

/**
 * What one sees of a new land before the battle begins: the eye glides from its far end low over it, goes round what is
 * worth a look and climbs to where the player will look from.
 * @param {object} parts
 * @param {object} parts.end the view it ends with: { target, distance, yaw, tilt, lens }
 * @param {{ width: number, depth: number }} parts.size of the land, metres
 * @param {boolean} parts.isKnown whether the whole land may be seen
 * @param {Place[]} parts.places
 * @param {Air} parts.air
 */
export function arrival({ end, size, isKnown, places, air }) {
  const isMoving = true;
  if (!places.length)
    return { keys: evenly(isKnown ? across(end, size) : around(end), isKnown ? LONG : SHORT), isMoving };
  const way = [...places].sort((a, b) => flat(b.target, end.target) - flat(a.target, end.target));
  const [first] = isKnown ? before(way[0], end, size) : around(end);
  return { ...tour(first, way, end, air), isMoving };
}

/** Where the eye is before it comes to the first place: behind it, high enough to see the land. */
function before({ target }, end, { width, depth }) {
  const inside = (value, size) => clamp(value, BORDER, size - BORDER);
  const [dx, dz] = [target.x - end.target.x, target.z - end.target.z];
  const away = Math.hypot(dx, dz) || 1;
  const x = inside(target.x + (dx / away) * 40, width);
  const z = inside(target.z + (dz / away) * 40, depth);
  return [place(end, x, z, { distance: 62, tilt: 21, yaw: end.yaw + clamp(radToDeg(Math.atan2(dx, dz)), -80, 80) })];
}

/**
 * Something happens elsewhere: the eye goes there, round it, and back to where it was.
 * @param {object} view where it is now
 * @param {Place[]} places
 * @param {object} end where it shall be afterwards
 * @param {Air} air
 */
export const visit = (view, places, end, air) => tour(view, places, end, air);
