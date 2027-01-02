import * as THREE from 'three';
import { HURTS } from './injuryshader.js';

/**
 * The wounds of a leader who has lost life points. Every body has the same places for them, each found once on its shape
 * in the pose the shape was made in; injuryshader.js draws them. The more he has lost the more of them there are, and the
 * wider each one is open.
 */

/** Life points of a leader who is unhurt. */
export const UNHURT = 9;

/**
 * The places: between two joints, at a share of the way (`up`: so many metres above it instead); from which side one sees
 * it, x to his left, z ahead; how the cut lies, degrees from the horizontal; half its length and width when it is wide
 * open, metres; with how many lost life points it appears.
 */
const PLACES = [
  { on: ['upper_arm_L', 'forearm_L'], at: 0.5, looks: [0.75, 0, 0.66], slant: 24, size: [0.062, 0.017], lost: 1 },
  { on: ['thigh_R', 'shin_R'], at: 0.5, looks: [-0.3, 0, 1], slant: -28, size: [0.085, 0.021], lost: 2 },
  { on: ['head_joint'], up: 0.075, looks: [0.62, 0, 1], slant: 38, size: [0.036, 0.006], lost: 2 },
  { on: ['spine_003', 'spine_002'], at: 0.15, looks: [-0.3, 0, 1], slant: -38, size: [0.135, 0.022], lost: 3 },
  { on: ['forearm_R', 'hand_R'], at: 0.45, looks: [-0.72, 0, 0.7], slant: 35, size: [0.058, 0.015], lost: 3 },
  { on: ['spine_002', 'spine_001'], at: 0.4, looks: [0.35, 0, -1], slant: 48, size: [0.15, 0.026], lost: 4 },
  { on: ['head_joint'], up: 0.155, looks: [-0.38, 0.1, 1], slant: 12, size: [0.033, 0.007], lost: 4 },
  { on: ['spine_002', 'spine_001'], at: 0.7, looks: [0.55, 0, 0.85], slant: 14, size: [0.1, 0.024], lost: 5 },
  { on: ['thigh_L', 'shin_L'], at: 0.62, looks: [0.55, 0, 0.85], slant: 30, size: [0.08, 0.02], lost: 5 },
  { on: ['upper_arm_R', 'forearm_R'], at: 0.2, looks: [-0.8, 0.1, 0.6], slant: -30, size: [0.07, 0.02], lost: 6 },
  { on: ['shin_L', 'foot_L'], at: 0.4, looks: [0.25, 0, 1], slant: -35, size: [0.06, 0.016], lost: 6 },
  { on: ['spine_003', 'spine_002'], at: 0.55, looks: [0.4, 0, 1], slant: 52, size: [0.12, 0.02], lost: 7 },
  { on: ['thigh_R', 'shin_R'], at: 0.35, looks: [-0.5, 0, -1], slant: 25, size: [0.09, 0.022], lost: 7 },
  { on: ['forearm_L', 'hand_L'], at: 0.4, looks: [0.75, 0, 0.66], slant: -32, size: [0.055, 0.014], lost: 8 },
];
/** The sizes are meant for somebody so tall, metres. */
const TALL = 1.8;
/** What is farther from the bone than this, metres, belongs to something else. */
const FARTHEST = 0.5;
/** Clothes farther from the bone than this, metres, and all on his back hang: there is no skin right behind them. */
const CLOSE = 0.18;
const UP = new THREE.Vector3(0, 1, 0);

/** What is seen in a wound and runs out of it, by what is in a body (effects/gore.js); nothing else can be wounded so. */
const FLESH = {
  red: { uFlesh: [0.3, 0.14, 0.09], uBlood: [0.055, 0.0018, 0.0014] },
  dark: { uFlesh: [0.12, 0.1, 0.075], uBlood: [0.013, 0.005, 0.004] },
};

/** With so many lost life points appears what never does. */
const NEVER = 1000;

const nothing = () => Array.from({ length: HURTS }, () => new THREE.Vector4(0, 0, 0, NEVER));
/** For those who show none. */
export const UNMARKED = {
  uHurtAt: { value: nothing() },
  uHurtAlong: { value: nothing() },
  uHurtAcross: { value: nothing() },
  uFlesh: { value: new THREE.Vector3() },
  uBlood: { value: new THREE.Vector3() },
};

/** Where a ray from inside a shape leaves it for the last time: { at, normal, far }, null when nothing is there. */
function surface({ index, attributes: { position } }, from, way) {
  const ray = new THREE.Ray(from, way);
  const corners = [0, 1, 2].map(() => new THREE.Vector3());
  let last = null;
  for (let i = 0; i < index.count; i += 3) {
    corners.forEach((corner, k) => corner.fromBufferAttribute(position, index.getX(i + k)));
    const at = ray.intersectTriangle(...corners, false, new THREE.Vector3());
    const far = at?.distanceTo(from);
    if (at && far < FARTHEST && far > (last?.far ?? 0))
      last = { at, far, normal: new THREE.Triangle(...corners).getNormal(new THREE.Vector3()) };
  }
  if (last?.normal.dot(way) < 0) last.normal.negate();
  return last;
}

/**
 * Finds the places on a body.
 * @param {{ bones: THREE.Bone[], boneInverses: THREE.Matrix4[] }} skeleton inverses in metres
 * @param {THREE.BufferGeometry} shape
 * @param {{ height: number, blood: string }} of how tall he is, and what is in him
 * @returns {object} uniforms, see injuryshader.js
 */
export function injuriesOn({ bones, boneInverses }, shape, { height, blood }) {
  if (!FLESH[blood]) return UNMARKED;
  const placeOf = (name) => {
    const joint = bones.findIndex((bone) => bone.name === name);
    return joint < 0 ? null : new THREE.Vector3().setFromMatrixPosition(boneInverses[joint].clone().invert());
  };
  const [uHurtAt, uHurtAlong, uHurtAcross] = [nothing(), nothing(), nothing()];
  const scale = height / TALL;
  PLACES.forEach(({ on, at = 0, up = 0, looks, slant, size, lost }, i) => {
    const [from, to = from] = on.map(placeOf);
    if (!from || !to) return;
    const bone = from
      .clone()
      .lerp(to, at)
      .addScaledVector(UP, up * scale);
    const way = new THREE.Vector3(...looks).normalize();
    const found = surface(shape, bone, way);
    if (!found) return;
    const out = found.normal.add(way).normalize();
    const level = new THREE.Vector3().crossVectors(UP, out).normalize();
    const along = level.applyAxisAngle(out, THREE.MathUtils.degToRad(slant));
    const across = new THREE.Vector3().crossVectors(out, along);
    const [long, wide] = size.map((half) => half * scale);
    uHurtAt[i].set(...found.at.toArray(), lost);
    uHurtAlong[i].set(...along.divideScalar(long).toArray(), +(way.z > 0 && found.far < CLOSE * scale));
    uHurtAcross[i].set(...across.divideScalar(wide).toArray(), i);
  });
  const colours = Object.entries(FLESH[blood]).map(([name, colour]) => [name, { value: new THREE.Vector3(...colour) }]);
  return {
    uHurtAt: { value: uHurtAt },
    uHurtAlong: { value: uHurtAlong },
    uHurtAcross: { value: uHurtAcross },
    ...Object.fromEntries(colours),
  };
}
