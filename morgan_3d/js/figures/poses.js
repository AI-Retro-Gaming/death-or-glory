import * as THREE from 'three';
import { STRAP } from './strap.js';

/**
 * The movements of one figure as a picture for the graphics card: a row per moment, three points (the upper rows of a
 * matrix) per joint, and one more: how high the ground is on which cloth comes to lie, and the number of joints of the
 * body. A movement gets its rows when it is used for the first time.
 */

/** So many moments of a second are kept: of what goes on and on, of a loop longer than CALM seconds, and of what happens once and fast. */
const MOMENTS = { loop: 24, calm: 12, once: 32 };
const CALM = 5;
/** The ground is out of reach of the cloth in this movement. */
const DEEP = -99;
const SOCKETS = ['hand_socket_r', 'hand_socket_l', STRAP, 'seat'];

export class Poses {
  /** The picture, as a uniform: it is replaced when more movements need room. */
  texture = { value: null };
  /** Joint numbers of the places where something is held: right hand, left hand, forearm with a shield, saddle, and those of extras.js. */
  sockets = {};
  /** Corrects what does not suit this figure in a movement (fit.js), if it holds something. */
  fit = null;
  /** Lets who falls lie on the ground (ground.js), if the figure has movements of its own kind of body. */
  ground = null;
  #root;
  #bones;
  #inverses;
  #held;
  #extras;
  #clips;
  #mixer;
  #columns;
  #data = new Float32Array(0);
  #ranges = new Map();
  #used = 0;

  /**
   * @param {THREE.Object3D} root the figure with its joints
   * @param {THREE.Skeleton} skeleton inverses in metres
   * @param {Map<string, THREE.AnimationClip>} clips
   * @param {Record<string, { place: Function, over?: Function }>} [extras] joints beyond those of the body (extras.js,
   *   cape.js), by name; over: looks at a whole movement before its moments are asked for
   */
  constructor(root, skeleton, clips, extras = {}) {
    this.#root = root;
    this.#bones = skeleton.bones;
    this.#inverses = skeleton.boneInverses;
    this.#clips = clips;
    this.#mixer = new THREE.AnimationMixer(root);
    this.#held = SOCKETS.map((name) => root.getObjectByName(name)).filter(Boolean);
    this.#extras = Object.values(extras);
    const names = [...this.#held.map(({ name }) => name), ...Object.keys(extras)];
    names.forEach((held, i) => (this.sockets[held] = this.#bones.length + i));
    this.#columns = (this.#bones.length + names.length) * 3 + 1;
  }

  /** The row of a movement at a time, between two moments if need be. */
  row({ clip, duration, loop }, time) {
    const [first, steps] = this.#range(clip, loop);
    const share = loop
      ? THREE.MathUtils.euclideanModulo(time / duration, 1)
      : Math.min(Math.max(time / duration, 0), 1);
    return first + Math.min(share * steps, steps - 1e-3);
  }

  prepare(clips) {
    for (const clip of clips) this.#range(clip);
  }

  /**
   * Where a joint is in a row, seen from the figure's place, into `out`; or a point so far along what it holds, metres.
   */
  point(joint, row, out, along = 0) {
    const at = (y, r) => {
      const start = (y * this.#columns + joint * 3 + r) * 4;
      return this.#data[start + 3] + this.#data[start + 1] * along;
    };
    const y = Math.floor(row);
    const share = row - y;
    return out.set(...[0, 1, 2].map((r) => at(y, r) * (1 - share) + at(Math.min(y + 1, this.#used - 1), r) * share));
  }

  /** Where a place of the pose the shape was made in has got to with a joint in a row, seen from the figure's place. */
  carry(joint, row, { x, y, z }, out) {
    const at = (line, r) => {
      const [a, b, c, d] = this.#data.subarray((line * this.#columns + joint * 3 + r) * 4);
      return a * x + b * y + c * z + d;
    };
    const line = Math.floor(row);
    const share = row - line;
    const next = Math.min(line + 1, this.#used - 1);
    return out.set(...[0, 1, 2].map((r) => at(line, r) * (1 - share) + at(next, r) * share));
  }

  bone(name) {
    return this.#bones.findIndex((bone) => bone.name === name);
  }

  dispose() {
    this.texture.value?.dispose();
    this.#mixer.uncacheRoot(this.#root);
  }

  #range(name, loop) {
    return this.#ranges.get(name) ?? this.#bake(name, loop);
  }

  #bake(name, loop) {
    const clip = this.#clips.get(name);
    if (!clip) throw new Error(`No movement "${name}"`);
    const pace = !loop ? MOMENTS.once : clip.duration > CALM ? MOMENTS.calm : MOMENTS.loop;
    const steps = Math.max(2, Math.ceil(clip.duration * pace));
    const range = [this.#used, steps];
    this.#ranges.set(name, range);
    this.#reserve(this.#used + steps + 1);
    const action = this.#mixer.clipAction(clip);
    action.play();
    const show = (i) => {
      action.time = Math.min((i / steps) * clip.duration, clip.duration - 1e-4);
      this.#mixer.update(0);
      this.#root.updateMatrixWorld(true);
    };
    const correct = this.fit?.over(name, steps + 1, show, loop);
    const sinks = this.ground?.over(name, steps + 1, show);
    const floor = this.ground?.isIn(name) ? 0 : DEEP;
    this.#extras.forEach((extra) => extra.over?.(name, steps + 1, show, loop));
    for (let i = 0; i <= steps; i++) {
      show(i);
      // the mixer only sets what the movement changes: a correction is taken back
      const joints = correct ? [...this.#bones, ...this.#held] : [];
      const turns = joints.map((joint) => joint.quaternion.clone());
      correct?.(i);
      this.#write(this.#used + i, { clip: name, time: (i / steps) * clip.duration, step: i }, floor, sinks?.[i]);
      turns.forEach((turn, k) => joints[k].quaternion.copy(turn));
    }
    action.stop();
    this.#used += steps + 1;
    this.texture.value.needsUpdate = true;
    return range;
  }

  #write(row, moment, floor, sinks = 0) {
    const start = row * this.#columns * 4;
    this.#data.set([floor, this.#bones.length], start + (this.#columns - 1) * 4);
    const matrix = new THREE.Matrix4();
    const put = ({ elements: e }, joint) => {
      for (let r = 0; r < 3; r++)
        for (let c = 0; c < 4; c++) this.#data[start + (joint * 3 + r) * 4 + c] = e[c * 4 + r];
      this.#data[start + joint * 12 + 7] -= sinks;
    };
    this.#bones.forEach((bone, i) => put(matrix.multiplyMatrices(bone.matrixWorld, this.#inverses[i]), i));
    this.#held.forEach((node, i) => put(node.matrixWorld, this.#bones.length + i));
    this.#extras.forEach((extra, i) => {
      extra.place(moment, matrix);
      put(matrix, this.#bones.length + this.#held.length + i);
    });
  }

  #reserve(rows) {
    const width = this.#columns;
    const height = this.#data.length / 4 / width;
    if (rows <= height) return;
    const more = Math.ceil((rows * 1.4) / 64) * 64;
    const data = new Float32Array(width * more * 4);
    data.set(this.#data);
    this.#data = data;
    this.texture.value?.dispose();
    const texture = new THREE.DataTexture(data, width, more, THREE.RGBAFormat, THREE.FloatType);
    texture.minFilter = texture.magFilter = THREE.NearestFilter;
    texture.generateMipmaps = false;
    this.texture.value = texture;
  }
}
