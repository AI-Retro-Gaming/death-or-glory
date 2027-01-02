import * as THREE from 'three';
import { around, at, mean, rehung } from './cloth.js';

/**
 * A cloak that hangs. In its file it is tied to the chest and would stand off like a board when somebody bends: from
 * the waist down it gets joints of its own (two of the extras in poses.js). `cape` at the hips lets it hang straight down
 * or lie on what is in its way, a leg that is behind or the ground; behind a galloping horse it flies. `hem`, half way
 * down, comes after it and flutters when somebody runs.
 */

/** So many points below the hips that follow the chest make a cloak. */
const LEAST = 30;
const CHEST = 'spine_003';
const WAIST = 'spine_002';
const LEGS = ['shin_L', 'shin_R', 'foot_L', 'foot_R'];
/** Before the hips, metres, cloth goes with them and not with the cloak. */
const FRONT = { from: -0.04, to: 0.06 };
/** How far it is lifted at most, radians. */
const MOST = 1.35;
/** Behind a galloping horse: it flies over the back of the horse, and the hem hangs down behind, radians. */
const GALLOP = { clip: 'ride_run', lift: 1.28, hem: -0.35 };
/** The movements of who sits on a horse, high above the ground. */
const RIDING = /^ride_(?!fall)/;
/** A calf is thicker than its bone: room for it, radians. */
const CALF = 0.12;
/** How fast it falls back, radians in a moment. */
const FALLS = 0.07;
/** The hem comes so many moments later, and swings out by so much of the difference, radians at most. */
const LATE = { moments: 3, share: 1.3, most: 0.5 };
/** How it flutters in a run: how often in a round of the movement, how far, and how far it is blown up. */
const FLUTTER = { clip: /_run$|^run$/, waves: 2, far: 0.16, up: 0.12 };
/** So far above and below its joint, metres, the cloth passes to the hem. */
const SOFT = 0.12;
/** How upright the hips are when it hangs freely; whoever lies has it along the body. */
const UPRIGHT = { from: 0.35, to: 0.75 };

const { smoothstep, euclideanModulo, clamp } = THREE.MathUtils;
const [X, Y] = [new THREE.Vector3(1, 0, 0), new THREE.Vector3(0, 1, 0)];
const range = (count) => Array.from({ length: count }, (_, i) => i);

/** Lets the cloth rise with what pushes it and fall slowly; it is never lower than what it lies on. */
export function swung(lifts, loop) {
  const last = lifts.length - 1;
  const falling = [...lifts];
  for (let i = loop ? -last : 1; i <= last; i++) {
    const k = loop ? euclideanModulo(i, last) : i;
    falling[k] = Math.max(falling[k], at(falling, i - 1, loop) - FALLS);
  }
  const highest = around(falling, loop).map((near) => Math.max(...near));
  return around(highest, loop).map(mean);
}

export class Cape {
  #hips;
  #inverse;
  #legs;
  /** Places in the pose the shape was made in: where the cloak bends, and how far it reaches down from there. */
  #hinge;
  #length;
  /** Where the hem begins to swing. */
  #half;
  /** How far ahead the hips are. */
  #middle;
  /** Heights: down to `chest` it follows the chest, at `waist` the waist, from the hips down it hangs. */
  #heights;
  #joints;
  /** By moment of the movement, radians: how far it is lifted, and how far the hem is turned up from there. */
  #lifts = [];
  #curls = [];

  /**
   * @param {{ bones: THREE.Bone[], boneInverses: THREE.Matrix4[] }} skeleton inverses in metres
   * @param {THREE.BufferGeometry} shape the body
   * @returns {Cape | null} null for whoever wears none
   */
  static of(skeleton, shape) {
    const cape = new Cape(skeleton);
    return cape.#isWhole && cape.#measure(shape) ? cape : null;
  }

  constructor({ bones, boneInverses }) {
    const numberOf = (name) => bones.findIndex((bone) => bone.name === name);
    const placeOf = (joint) => new THREE.Vector3().setFromMatrixPosition(boneInverses[joint].clone().invert());
    this.#joints = { hips: numberOf('hips'), waist: numberOf(WAIST), chest: numberOf(CHEST) };
    const legs = LEGS.map(numberOf);
    if (Math.min(...Object.values(this.#joints), ...legs) < 0) return;
    this.#hips = bones[this.#joints.hips];
    this.#inverse = boneInverses[this.#joints.hips];
    this.#hinge = placeOf(this.#joints.hips);
    this.#middle = this.#hinge.z;
    const waist = placeOf(this.#joints.waist).y;
    this.#heights = { chest: waist, waist: (waist + this.#hinge.y) / 2, hips: this.#hinge.y };
    this.#legs = legs.map((joint) => ({ bone: bones[joint], at: placeOf(joint) }));
  }

  /** Its joints for the picture of poses. */
  get extras() {
    return {
      cape: { over: (...movement) => this.#over(...movement), place: ({ step }, out) => this.#place(step, out) },
      hem: { place: ({ step }, out) => this.#placeHem(step, out) },
    };
  }

  /** Heights between which it hangs free in the pose the shape was made in: its hem and the hips, metres. */
  get ends() {
    return [this.#heights.hips - this.#length, this.#heights.hips];
  }

  /**
   * The same shape with its cloak on its joints.
   * @param {{ cape: number, hem: number }} joints their numbers
   */
  hang(shape, joints) {
    const own = [joints.cape, joints.hem];
    return rehung(shape, (shares, { y, z }) => this.#share(shares, y, z, joints), { own, body: this.#joints.hips });
  }

  /**
   * How far it is lifted in every moment of a movement.
   * @param {(moment: number) => void} show moves the joints
   */
  #over(clip, count, show, loop) {
    const isGallop = clip === GALLOP.clip;
    const least = isGallop ? GALLOP.lift : 0;
    const up = isGallop ? GALLOP.hem : FLUTTER.up;
    const lift = RIDING.test(clip) ? () => 0 : () => this.#lift();
    const lifts = range(count).map((i) => {
      show(i);
      return clamp(lift(), least, MOST);
    });
    this.#lifts = swung(lifts, loop);
    this.#curls = this.#lifts.map((lift, i) => {
      const before = loop ? euclideanModulo(i - LATE.moments, count - 1) : Math.max(0, i - LATE.moments);
      const late = clamp((this.#lifts[before] - lift) * LATE.share, -LATE.most, LATE.most);
      const wave = Math.sin((i / (count - 1)) * FLUTTER.waves * 2 * Math.PI);
      return late + (FLUTTER.clip.test(clip) ? up + FLUTTER.far * wave : 0);
    });
  }

  #place(step, out) {
    const { hips, turn, yaw } = this.#pose();
    const isFree = smoothstep(hips.elements[5], UPRIGHT.from, UPRIGHT.to);
    const hanging = new THREE.Quaternion().setFromAxisAngle(Y, yaw);
    hanging.multiply(new THREE.Quaternion().setFromAxisAngle(X, this.#lifts[step]));
    const hinge = this.#hinge.clone().applyMatrix4(hips);
    out.makeRotationFromQuaternion(turn.slerp(hanging, isFree)).setPosition(hinge);
    out.multiply(new THREE.Matrix4().makeTranslation(this.#hinge.clone().negate()));
  }

  /** Turned up from where the cloak has it. */
  #placeHem(step, out) {
    this.#place(step, out);
    out.multiply(new THREE.Matrix4().makeRotationX(this.#curls[step]).setPosition(this.#half));
    out.multiply(new THREE.Matrix4().makeTranslation(this.#half.clone().negate()));
  }

  get #isWhole() {
    return !!this.#hips;
  }

  /** Finds the cloak: where it passes the hips and how far down it goes. */
  #measure({ attributes: { position, skinIndex, skinWeight } }) {
    const { hips } = this.#heights;
    const isOnChest = (i) =>
      [0, 1, 2, 3].some(
        (k) => skinIndex.getComponent(i, k) === this.#joints.chest && skinWeight.getComponent(i, k) > 0.3,
      );
    const cloth = range(position.count).filter((i) => position.getY(i) < hips && isOnChest(i));
    if (cloth.length < LEAST) return false;
    const behind = cloth.map((i) => position.getZ(i)).sort((a, b) => a - b);
    this.#hinge.z = Math.min(this.#hinge.z, behind[behind.length >> 2]);
    this.#length = hips - Math.min(...cloth.map((i) => position.getY(i)));
    this.#half = new THREE.Vector3(0, hips - this.#length / 2, this.#hinge.z);
    return true;
  }

  /** Takes what is below the chest from it and gives it to the waist and the cloak. */
  #share(shares, y, z, joints) {
    const { chest, waist, hips } = this.#joints;
    const held = shares.get(chest) ?? 0;
    const heights = this.#heights;
    if (!held || y >= heights.chest) return;
    const add = (bone, share) => share > 0 && shares.set(bone, (shares.get(bone) ?? 0) + held * share);
    const above = clamp((y - heights.waist) / (heights.chest - heights.waist), 0, 1);
    const hangs = clamp((heights.waist - y) / (heights.waist - heights.hips), 0, 1);
    const front = smoothstep(z - this.#middle, FRONT.from, FRONT.to);
    shares.delete(chest);
    add(chest, above);
    add(waist, 1 - above - hangs);
    add(hips, hangs * front);
    const low = smoothstep(this.#half.y - y, -SOFT, SOFT);
    add(joints.cape, hangs * (1 - front) * (1 - low));
    add(joints.hem, hangs * (1 - front) * low);
  }

  /** How the hips have moved and turned since the shape was made, and where they look. */
  #pose() {
    const hips = new THREE.Matrix4().multiplyMatrices(this.#hips.matrixWorld, this.#inverse);
    const turn = new THREE.Quaternion().setFromRotationMatrix(hips);
    return { hips, turn, yaw: Math.atan2(hips.elements[8], hips.elements[10]) };
  }

  /** How far it must be lifted to lie on the legs and not in them, nor in the ground, radians. */
  #lift() {
    const { hips, yaw } = this.#pose();
    const hinge = this.#hinge.clone().applyMatrix4(hips);
    const slope = (from, to, turned) => {
      const way = to.clone().sub(from).applyAxisAngle(Y, -turned);
      return Math.atan2(-way.z, Math.max(-way.y, 0.05));
    };
    const legs = this.#legs.map(({ bone, at }) => {
      const now = new THREE.Vector3().setFromMatrixPosition(bone.matrixWorld);
      return slope(hinge, now, yaw) - slope(this.#hinge, at, 0);
    });
    const ground = Math.acos(clamp(hinge.y / this.#length, 0, 1));
    const behind = Math.max(0, ...legs);
    return Math.max(ground, behind + Math.min(behind, CALF));
  }
}
