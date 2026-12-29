import * as THREE from 'three';
import { around, mean, rehung } from './cloth.js';

/**
 * A wide sleeve that hangs. In its file it is tied to the forearm and would stand off like a board when the arm is
 * lifted: what is far from the bone gets a joint of its own (one of the extras in poses.js) that turns it about the
 * forearm until it hangs down.
 */

/** From so far from the bone on, metres, the cloth begins to hang, and from there on it only hangs. */
const LOOSE = { from: 0.06, to: 0.18 };
/** How far an arm must be from hanging down or pointing up for the cloth to have a side it falls to. */
const SIDE = { from: 0.15, to: 0.5 };
/** The cloth of an arm that points up keeps so much of its width. */
const WIDTH = 0.5;

const { smoothstep } = THREE.MathUtils;
const DOWN = new THREE.Vector3(0, -1, 0);

export class Sleeve {
  #arm;
  #inverse;
  /** Joint numbers: those the cloth hangs on in its file, the forearm first. */
  #joints;
  /** In the pose the shape was made in: the elbow, the forearm, the way it points, and the way the cloth hangs. */
  #elbow;
  #bone;
  #along;
  #way;
  /** By moment of the movement: the way the cloth hangs. */
  #ways = [];

  /**
   * @param {{ bones: THREE.Bone[], boneInverses: THREE.Matrix4[] }} skeleton inverses in metres
   * @param {'L' | 'R'} side
   * @param {THREE.BufferGeometry} shape the body
   */
  constructor({ bones, boneInverses }, side, shape) {
    const names = ['forearm', 'hand', 'upper_arm'].map((name) => `${name}_${side}`);
    this.#joints = names.map((name) => bones.findIndex((bone) => bone.name === name));
    const [arm, hand] = this.#joints;
    const placeOf = (joint) => new THREE.Vector3().setFromMatrixPosition(boneInverses[joint].clone().invert());
    [this.#arm, this.#inverse] = [bones[arm], boneInverses[arm]];
    this.#elbow = placeOf(arm);
    this.#bone = new THREE.Line3(this.#elbow, placeOf(hand));
    this.#along = this.#bone.delta(new THREE.Vector3()).normalize();
    this.#way = this.#measure(shape);
  }

  /** The joint for the picture of poses. */
  get extra() {
    return { over: (...movement) => this.#over(...movement), place: ({ step }, out) => this.#place(step, out) };
  }

  /** The same shape with its sleeve on its joint. */
  hang(shape, joint) {
    const share = (shares, point) => {
      const held = this.#heldOf(shares);
      const loose = held && smoothstep(this.#from(point).dot(this.#way), LOOSE.from, LOOSE.to);
      if (!loose) return;
      for (const own of this.#joints) if (shares.has(own)) shares.set(own, shares.get(own) * (1 - loose));
      shares.set(joint, held * loose);
    };
    return rehung(shape, share, { own: [joint], body: this.#joints[0] });
  }

  /** Looks where the cloth falls in every moment of a movement; it swings a little. */
  #over(clip, count, show, loop) {
    const ways = Array.from({ length: count }, (_, i) => {
      show(i);
      return this.#fall();
    });
    this.#ways = around(ways, loop).map((near) => new THREE.Vector3(...['x', 'y', 'z'].map((c) => mean(near.map((way) => way[c]))))); // prettier-ignore
  }

  #place(step, out) {
    const { now, along, way } = this.#pose();
    const falls = this.#ways[step].clone();
    falls.addScaledVector(along, -falls.dot(along));
    falls.lengthSq() > 1e-6 ? falls.normalize() : falls.copy(way);
    const turn = new THREE.Matrix4().makeRotationAxis(along, turnFrom(way, falls, along));
    const elbow = this.#elbow.clone().applyMatrix4(now);
    out.makeTranslation(elbow).multiply(leaning(falls, along)).multiply(turn);
    out.multiply(new THREE.Matrix4().makeTranslation(elbow.negate())).multiply(now);
  }

  /** The way the cloth falls now: down, if the arm leaves it a side. */
  #fall() {
    const { along, way } = this.#pose();
    const down = DOWN.clone().addScaledVector(along, -DOWN.dot(along));
    const free = smoothstep(down.length(), SIDE.from, SIDE.to);
    return way.applyAxisAngle(along, turnFrom(way, down, along) * free);
  }

  /** How the forearm has moved since the shape was made, where it points, and where the cloth would go with it. */
  #pose() {
    const now = new THREE.Matrix4().multiplyMatrices(this.#arm.matrixWorld, this.#inverse);
    const turned = (way) => way.clone().transformDirection(now);
    return { now, along: turned(this.#along), way: turned(this.#way) };
  }

  #heldOf(shares) {
    return this.#joints.reduce((sum, joint) => sum + (shares.get(joint) ?? 0), 0);
  }

  /** From the bone to a point. */
  #from(point) {
    return point.clone().sub(this.#bone.closestPointToPoint(point, true, new THREE.Vector3()));
  }

  /** Which way what is far from the bone lies. */
  #measure({ attributes: { position, skinIndex, skinWeight } }) {
    const way = new THREE.Vector3();
    const [arm, hand] = this.#joints;
    for (let i = 0; i < position.count; i++) {
      const isHeld = (k) => [arm, hand].includes(skinIndex.getComponent(i, k)) && skinWeight.getComponent(i, k) > 0.3;
      if (![0, 1, 2, 3].some(isHeld)) continue;
      const from = this.#from(new THREE.Vector3().fromBufferAttribute(position, i));
      if (from.length() > LOOSE.to) way.add(from);
    }
    way.addScaledVector(this.#along, -way.dot(this.#along));
    return way.lengthSq() > 0 ? way.normalize() : way.crossVectors(this.#along, new THREE.Vector3(1, 0, 0)).normalize();
  }
}

/** The angle about an axis from one way to another. */
function turnFrom(from, to, axis) {
  return Math.atan2(from.clone().cross(to).dot(axis), from.dot(to));
}

/** The cloth of an arm that points up hangs down along it, towards the elbow. */
function leaning(way, along) {
  const up = Math.max(0, along.y);
  const to = way.clone().multiplyScalar(Math.max(WIDTH, Math.sqrt(1 - up * up)));
  const { x, y, z } = to.addScaledVector(along, -up).sub(way);
  const [a, b, c] = way.toArray();
  return new THREE.Matrix4().set(1 + x * a, x * b, x * c, 0, y * a, 1 + y * b, y * c, 0, z * a, z * b, 1 + z * c, 0, 0, 0, 0, 1); // prettier-ignore
}
