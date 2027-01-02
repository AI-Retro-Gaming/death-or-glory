import { CELL } from '../figures/posts.js';
import { sizeOf } from '../kit/terrace.js';

/** From where the eye can look at a fight up there, in the order in which one likes it; and how much land lies behind. */
const EYES = [
  { yaw: 0, along: 'x', behind: ({ z }) => z },
  { yaw: 180, along: 'x', behind: ({ z }, [, h]) => h - z },
  { yaw: 90, along: 'z', behind: ({ x }) => x },
  { yaw: -90, along: 'z', behind: ({ x }, [w]) => w - x },
];
/** So much more land there has to be for the next one, metres. */
const RATHER = 12;
/** So far towards the eye nothing may hide the men, and so much higher it may be there for every metre. */
const TO_THE_EYE = 20;
const SIGHT = 0.3;
/** How far the floor is above whatever stands there, metres. */
const ABOVE = 0.15;

/**
 * The place of a fight on a wall or a tower: a terrace along it, as wide as the men need it, and so high that neither
 * trees nor roofs reach through its floor.
 * @param {object} site the wall or tower, see Posts.at
 * @param {(x: number, z: number) => { top: number, ground: number }} land the height of whatever stands at a place, and of
 *   the ground there
 * @param {[number, number]} size of the map, metres
 * @returns {{ kind: string, x: number, z: number, y: number, yaw: number, ground: number }} see kit/terrace.js
 */
export function lookout(site, land, size) {
  const { kind, x, z, h, along } = site;
  const eyes = EYES.filter((eye) => !along || eye.along === along);
  const { yaw } = eyes.reduce((best, eye) => (eye.behind(site, size) > best.behind(site, size) + RATHER ? eye : best));
  const [long, deep] = sizeOf(kind);
  let [y, ground] = [h, Infinity];
  for (let right = -long / 2; right <= long / 2; right += CELL)
    for (let near = -deep / 2; near <= TO_THE_EYE; near += CELL) {
      const here = land(...at({ x, z, yaw }, right, near));
      const before = Math.max(0, near - deep / 2);
      y = Math.max(y, here.top + ABOVE - before * SIGHT);
      if (!before) ground = Math.min(ground, here.ground);
    }
  return { kind, x, z, y, yaw, ground };
}

/** Whether a point of the map is on it. */
export function isOn(place, x, z) {
  const [long, deep] = sizeOf(place.kind);
  const turn = (place.yaw * Math.PI) / 180;
  const [sin, cos] = [Math.sin(turn), Math.cos(turn)];
  const [dx, dz] = [x - place.x, z - place.z];
  return Math.abs(dx * cos - dz * sin) <= long / 2 && Math.abs(dx * sin + dz * cos) <= deep / 2;
}

/** A point of the map so far to the right of its middle and so much nearer to the eye. */
function at({ x, z, yaw }, right, near) {
  const turn = (yaw * Math.PI) / 180;
  const [sin, cos] = [Math.sin(turn), Math.cos(turn)];
  return [x + right * cos + near * sin, z - right * sin + near * cos];
}
