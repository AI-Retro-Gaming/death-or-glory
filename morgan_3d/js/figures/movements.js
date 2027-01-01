import * as THREE from 'three';
import { isAxeWork } from './manners.js';

/** The figure the movements of people were made on: hips so high above the ground, metres. */
const HIPS_OF_MOVEMENTS = 0.9234;
/** A shield on the arm asks for another left arm in movements of everybody: these tell it, and nothing else. */
const STRAPPED = '_strapped';
/** What the right hand holds, and how a gun lies in it otherwise than an axe: turned about its length. */
const GRIP = 'hand_socket_r';
const HALF_TURN = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), Math.PI);

/** The movements made to fit a figure: the hips travel less in a small one. */
function fitted(animations, hips) {
  const scale = hips / HIPS_OF_MOVEMENTS;
  return new Map(
    animations.map((animation) => {
      const clip = animation.clone();
      const travel = clip.tracks.find((track) => track.name === 'hips.position');
      if (travel) travel.values = travel.values.map((value) => value * scale);
      return [clip.name, clip];
    }),
  );
}

/** A movement in which some joints go as another one tells. */
function withJointsOf(clip, other) {
  const out = clip.clone();
  const told = new Set(other.tracks.map(({ name }) => name));
  out.tracks = [...out.tracks.filter(({ name }) => !told.has(name)), ...other.tracks];
  return out;
}

/**
 * A movement made for an axe, with a gun in the hands: without this half turn the gun would be upside down.
 * @param {THREE.Quaternion} rest how the hand holds something in movements that do not tell it
 */
function withGun(clip, rest) {
  const out = clip.clone();
  const name = `${GRIP}.quaternion`;
  const told = out.tracks.find((track) => track.name === name);
  const { times, values } = told ?? { times: [0], values: rest.toArray() };
  const turned = Array.from(times, (_, i) => new THREE.Quaternion().fromArray(values, i * 4).multiply(HALF_TURN));
  const track = new THREE.QuaternionKeyframeTrack(
    name,
    times,
    turned.flatMap((turn) => turn.toArray()),
  );
  out.tracks = [...out.tracks.filter((other) => other !== told), track];
  return out;
}

/**
 * The movements of a figure, by name: an animal brings its own, people share theirs, made to fit what they hold.
 * @param {{ scene: THREE.Object3D, animations: THREE.AnimationClip[], asset: object }} file of the figure
 * @param {object} how
 * @param {THREE.AnimationClip[]} [how.ofPeople] the movements of people, if it is one of them
 * @param {boolean} [how.isShielded] whether he has a shield on his left arm
 * @param {boolean} [how.hasGun]
 * @returns {Map<string, THREE.AnimationClip>}
 */
export function movementsOf(file, { ofPeople, isShielded, hasGun }) {
  if (!ofPeople) return new Map(file.animations.map((clip) => [clip.name, clip]));
  const clips = fitted(ofPeople, file.asset.extras.hip);
  for (const [name, clip] of clips) {
    if (!name.endsWith(STRAPPED)) continue;
    const whole = name.slice(0, -STRAPPED.length);
    if (isShielded) clips.set(whole, withJointsOf(clips.get(whole), clip));
    clips.delete(name);
  }
  const grip = hasGun && file.scene.getObjectByName(GRIP);
  if (grip) for (const [name, clip] of clips) if (isAxeWork(name)) clips.set(name, withGun(clip, grip.quaternion));
  return clips;
}
