import * as THREE from 'three';
import { Girth } from './girth.js';
import { STRAP } from './strap.js';
import { turnsOf } from './stroke.js';

/** Room between the body and the middle of what is held, metres. */
const ROOM = 0.02;
/** So close to the hand the thing may touch the body: it lies in the fist, not in the way. */
const FIST = 0.11;
/** What sticks out so far behind the fist, a pommel, is not in the way either. */
const POMMEL = 0.2;
const STEPS = 24;
/** What a hand may give way at most: turned, radians, and moved, metres. */
const MOST = { turn: 0.6, move: 0.24 };
/** How it does so: which share of the depth it moves, and how much the thing resists a turn, metres. */
const YIELDS = { move: 0.45, lever: 0.35 };
/** Rounds of making the corrections of a movement flow into each other. */
const ROUNDS = 3;
/** Moments over which they flow: of what the hand gives way, and of the joints of the arm that follow it. */
const SOFT = 1;
const FLOWING = 2.2;
/** Two corrections that agree less than this (1 for wholly) do not follow each other: the hand has changed its mind. */
const FOLLOWS = 0.8;
/** A hand that strays less than this from its place, seen from the shoulder, is still in a movement, metres. */
const STILL = 0.03;
const SPACING = 0.045;
/** Bend of a wrist, radians: up to `free` nothing is done about it, from `much` on all that can be done. */
const BEND = { free: 0.3, much: 0.7 };
/** How far a shaft may slant in the fist, radians. */
const SLANT = 0.61;
/** Rounds of turning the hand to the forearm, which moves with it. */
const TURNS = 4;

const vector = () => new THREE.Vector3();
const placeOf = (node, out = vector()) => out.setFromMatrixPosition(node.matrixWorld);

/** Points of a thing, seen from the hand: the middle line of a long one, all over a flat one. */
function pointsOf({ attributes: { position } }, isFlat) {
  const cells = new Map();
  const add = (key, p) => {
    const cell = cells.get(key) ?? cells.set(key, { sum: vector(), count: 0 }).get(key);
    cell.sum.add(p);
    cell.count++;
  };
  const p = vector();
  let [low, high] = [Infinity, -Infinity];
  for (let i = 0; i < position.count; i++) {
    p.fromBufferAttribute(position, i);
    low = Math.min(low, p.y);
    high = Math.max(high, p.y);
    const cell = (x) => Math.round(x / (isFlat ? 2 * SPACING : SPACING));
    add(isFlat ? `${cell(p.x)} ${cell(p.y)} ${cell(p.z)}` : cell(p.y), p);
  }
  if (!isFlat)
    for (let y = low; y <= high; y += SPACING) {
      const key = Math.round(y / SPACING);
      if (!cells.has(key)) cells.set(key, { sum: vector().setY(y), count: 1 });
    }
  const isInTheWay = (q) => (isFlat ? q.length() > FIST : q.y > FIST || q.y < -POMMEL);
  return [...cells.values()].map(({ sum, count }) => sum.divideScalar(count)).filter(isInTheWay);
}

/** The turn of a frame whose first two directions are at right angles. */
const frame = (x, y) => {
  const axes = new THREE.Matrix4().makeBasis(x, y, vector().crossVectors(x, y));
  return new THREE.Quaternion().setFromRotationMatrix(axes);
};

/** An arm that puts its hand where it is wanted; the elbow stays on its side. */
class Arm {
  #joints;
  /** Seen from the hand: where the fingers point and the line through the fist, towards the thumb. */
  #fingers;
  #fist;
  socket;

  /** @param {THREE.Object3D} root the figure in the pose its shape was made in @param {'R' | 'L'} side */
  constructor(root, side) {
    this.#joints = ['upper_arm', 'forearm', 'hand'].map((name) => root.getObjectByName(`${name}_${side}`));
    this.socket = root.getObjectByName(`hand_socket_${side.toLowerCase()}`);
    if (!this.isWhole) return;
    const [, , hand] = this.#joints;
    const knuckle = root.getObjectByName(`f_middle_01_${side}`);
    this.#fingers = (knuckle ?? this.socket).position.clone().normalize();
    this.#fist = vector().set(0, 1, 0).applyQuaternion(this.socket.quaternion);
    this.#fist.addScaledVector(this.#fingers, -this.#fist.dot(this.#fingers)).normalize();
    this.hand = hand;
  }

  /** Shoulder, elbow, wrist and what the hand holds. */
  get joints() {
    return [...this.#joints, this.socket];
  }

  get isWhole() {
    return this.#joints.every(Boolean) && !!this.socket;
  }

  get grip() {
    return placeOf(this.socket);
  }

  /** The way from the shoulder to the grip. */
  get stretch() {
    return this.grip.sub(placeOf(this.#joints[0]));
  }

  /** Where the thing in the hand points. */
  get shaft() {
    return vector().setFromMatrixColumn(this.socket.matrixWorld, 1).normalize();
  }

  /** The longest way from the shoulder to the wrist. */
  get #reach() {
    const [, fore, hand] = this.#joints;
    return (fore.position.length() + hand.position.length()) * 0.997;
  }

  /** Whether the arm is long enough to hold something at a place. */
  reaches(place) {
    const [upper, , hand] = this.#joints;
    return placeOf(upper).distanceTo(this.#wrist(place, hand.getWorldQuaternion(new THREE.Quaternion()))) < this.#reach;
  }

  /** @param {THREE.Vector3} place for the grip @param {THREE.Quaternion} turn of the hand, seen from the world */
  put(place, turn) {
    const [upper, fore, hand] = this.#joints;
    const held = turn.clone().multiply(hand.getWorldQuaternion(new THREE.Quaternion()));
    const [shoulder, elbow, wrist] = this.#joints.map((joint) => placeOf(joint));
    const goal = this.#wrist(place, held);
    const [a, b] = [fore.position.length(), hand.position.length()];
    const way = goal.clone().sub(shoulder);
    const length = Math.min(Math.max(way.length(), Math.abs(a - b) * 1.05), this.#reach);
    way.normalize();
    // the elbow turns with the line from the shoulder to the hand
    const swing = new THREE.Quaternion().setFromUnitVectors(wrist.sub(shoulder).normalize(), way);
    const side = elbow.clone().sub(shoulder).applyQuaternion(swing);
    side.addScaledVector(way, -side.dot(way)).normalize();
    const along = (a * a - b * b + length * length) / (2 * length);
    const bend = shoulder.clone().addScaledVector(way, along);
    bend.addScaledVector(side, Math.sqrt(Math.max(0, a * a - along * along)));
    this.#aim(upper, fore, bend);
    this.#aim(fore, hand, shoulder.addScaledVector(way, length));
    this.#set(hand, held);
  }

  /** @param {THREE.Vector3} place for the grip; the hand keeps its turn against the forearm, which carries something */
  lead(place) {
    const own = this.hand.quaternion.clone();
    this.put(place, new THREE.Quaternion());
    this.hand.quaternion.copy(own);
    this.hand.updateMatrixWorld(true);
  }

  /**
   * Takes the bend out of the wrist: the hand turns about the grip towards the forearm. A thing it holds keeps its
   * direction and lies slanting in the fist.
   * @param {THREE.Object3D} holder the socket of the thing, of this hand or of the other one
   */
  ease(holder) {
    const held = holder.getWorldQuaternion(new THREE.Quaternion());
    const shaft = vector().set(0, 1, 0).applyQuaternion(held);
    const place = this.grip;
    for (let i = 0; i < TURNS; i++) {
      const turn = this.#relief(shaft);
      if (!turn) break;
      this.put(place, turn);
      if (holder === this.socket) this.#set(holder, held);
    }
  }

  /** The turn that brings the hand in line with the forearm, as far as the shaft in it allows. */
  #relief(shaft) {
    const [, fore] = this.#joints;
    const turn = this.hand.getWorldQuaternion(new THREE.Quaternion());
    const [fingers, fist] = [this.#fingers, this.#fist].map((v) => v.clone().applyQuaternion(turn));
    const arm = placeOf(this.hand).sub(placeOf(fore)).normalize();
    const share = THREE.MathUtils.smoothstep(fingers.angleTo(arm), BEND.free, BEND.much);
    if (!share) return null;
    const line = shaft.clone().multiplyScalar(Math.sign(shaft.dot(fist)) || 1);
    const flat = (v) => v.clone().addScaledVector(line, -v.dot(line));
    const across = flat(arm).addScaledVector(flat(fingers), 0.2).normalize();
    const slant = Math.min(SLANT, across.angleTo(arm) / 2);
    const lean = new THREE.Quaternion().setFromAxisAngle(
      across.clone().cross(line).normalize(),
      slant * Math.sign(arm.dot(line)),
    );
    const goal = frame(across.applyQuaternion(lean), line.applyQuaternion(lean));
    goal.multiply(frame(this.#fingers, this.#fist).invert());
    return turn.clone().slerp(goal, share).multiply(turn.invert());
  }

  #wrist(place, held) {
    return place.clone().sub(this.socket.position.clone().applyQuaternion(held));
  }

  #aim(joint, end, goal) {
    const at = placeOf(joint);
    const turn = new THREE.Quaternion().setFromUnitVectors(
      placeOf(end).sub(at).normalize(),
      goal.clone().sub(at).normalize(),
    );
    this.#set(joint, turn.multiply(joint.getWorldQuaternion(new THREE.Quaternion())));
  }

  #set(joint, world) {
    joint.quaternion.copy(joint.parent.getWorldQuaternion(new THREE.Quaternion()).invert().multiply(world));
    joint.updateMatrixWorld(true);
  }
}

/**
 * Every moment of a movement as a mean of itself and those around it, `wide` moments to each side.
 * @param {T[]} moments @param {boolean} loop whether the last moment is the first one again
 * @param {(parts: [T, number][]) => T} mean of moments with their shares
 * @template T
 */
function smoothed(moments, loop, wide, mean) {
  const last = moments.length - 1;
  const at = (i) => moments[loop ? ((i % last) + last) % last : Math.min(last, Math.max(0, i))];
  const reach = Math.min(Math.ceil(2.5 * wide), loop ? Math.floor(last / 2) : last);
  const shares = Array.from({ length: 2 * reach + 1 }, (_, k) => Math.exp(-0.5 * ((k - reach) / wide) ** 2));
  const whole = shares.reduce((a, b) => a + b);
  return moments.map((_, i) => mean(shares.map((share, k) => [at(i + k - reach), share / whole])));
}

const meanVector = (parts) => parts.reduce((sum, [v, share]) => sum.addScaledVector(v, share), vector());

/** Whether a turn has to change its sign, which means the same turn, to go on from the one before. */
function isReversed(turn, before) {
  const agree = turn.dot(before);
  return Math.abs(agree) > FOLLOWS ? agree < 0 : turn.w * before.w < 0;
}

/**
 * The mean of corrections that follow each other. It goes the way they go; where they change from one side to the other
 * at once it goes by way of no correction, not of half a turn.
 */
function meanTurn(parts) {
  const sum = new THREE.Vector4(0, 0, 0, 0);
  const q = new THREE.Vector4();
  let sign = 1;
  parts.forEach(([turn, share], i) => {
    if (i && isReversed(turn, parts[i - 1][0])) sign = -sign;
    sum.addScaledVector(q.copy(turn), sign * share);
  });
  return new THREE.Quaternion().copy(sum.normalize());
}

const meanNumber = (parts) => parts.reduce((sum, [n, share]) => sum + n * share, 0);

/** The mean of all moments in each of them. */
function steady(moments, mean) {
  const all = mean(moments.map((moment) => [moment, 1 / moments.length]));
  return moments.map(() => all);
}

const areClose = (places) => places.every((place) => place.distanceTo(places[0]) < STILL);

/** What a hand gives way in every moment of a movement: turned about the grip, and moved. */
class Correction {
  constructor(count) {
    this.turns = Array.from({ length: count }, vector);
    this.moves = Array.from({ length: count }, vector);
  }

  get isNone() {
    return [...this.turns, ...this.moves].every((v) => v.lengthSq() < 1e-7);
  }

  soften(loop) {
    this.turns = smoothed(this.turns, loop, SOFT, meanVector);
    this.moves = smoothed(this.moves, loop, SOFT, meanVector);
  }
}

const turnOf = (v) => new THREE.Quaternion().setFromAxisAngle(v.clone().normalize(), v.length());

/**
 * Fits the movements to a figure. They were made on one man; others are stout, have longer arms or wear wide clothes.
 * What they hold keeps clear of the body, in movements with both hands the second hand is on the shaft, and in a stroke
 * the front of the weapon goes ahead.
 */
export class Fit {
  #root;
  #girth;
  #arms;
  #things;
  #isTwoHanded;
  #isLimp;
  #strokeOf;

  /**
   * @param {object} parts
   * @param {THREE.Object3D} parts.root the figure in the pose its shape was made in
   * @param {THREE.Bone[]} parts.bones
   * @param {THREE.BufferGeometry} parts.shape the closed shape of the body
   * @param {{ hand: 'r' | 'l', joint?: string, shape: THREE.BufferGeometry, isFlat: boolean }[]} parts.held seen from
   *   the joints that carry them: the hands, or the forearm with a shield (strap.js)
   * @param {(clip: string) => boolean} parts.isTwoHanded whether both hands hold the thing in a movement
   * @param {(clip: string) => boolean} [parts.isLimp] whether the hands are limp in a movement: no wrist is eased
   * @param {(clip: string) => ({ hit: number, duration: number } | null)} parts.strokeOf when a stroke lands and how
   *   long it takes, seconds; null for all other movements
   */
  constructor({ root, bones, shape, held, isTwoHanded, strokeOf, isLimp = () => false }) {
    this.#root = root;
    this.#arms = { r: new Arm(root, 'R'), l: new Arm(root, 'L') };
    this.#things = held
      .filter(({ hand }) => this.#arms[hand].isWhole)
      .map(({ hand, joint, shape: thing, isFlat }) => {
        const isStrapped = joint === STRAP;
        const carrier = isStrapped ? root.getObjectByName(STRAP) : this.#arms[hand].socket;
        return { hand, carrier, isStrapped, isFlat, points: pointsOf(thing, isFlat) };
      });
    this.#isTwoHanded = isTwoHanded;
    this.#strokeOf = strokeOf;
    this.#isLimp = isLimp;
    if (this.#things.length) this.#girth = new Girth(bones, shape);
  }

  /**
   * @param {string} clip name of the movement
   * @param {number} count moments of it
   * @param {(i: number) => void} show gives the figure the pose of a moment
   * @param {boolean} loop whether the last moment is the first one again
   * @returns {(i: number) => void} corrects the pose of a moment that is shown
   */
  over(clip, count, show, loop) {
    const both = this.#isTwoHanded(clip);
    const isLimp = this.#isLimp(clip);
    const corrections = this.#things.map((thing) => [thing, this.#clear(thing, count, show, loop)]);
    const turns = this.#turns(clip, count, show);
    const arms = Object.values(this.#arms).filter(({ isWhole }) => isWhole);
    const joints = arms.flatMap((arm) => arm.joints);
    const [stretches, reaches] = [[], []];
    // each moment is corrected for itself; what that adds to the movement of a joint must flow, or the arm twitches
    const added = Array.from({ length: count }, (_, i) => {
      show(i);
      stretches.push(arms.map((arm) => arm.stretch));
      const before = joints.map((joint) => joint.quaternion.clone());
      reaches.push(this.#correct(i, corrections, { both, isLimp, turned: turns?.[i] }));
      return joints.map((joint, k) => {
        const turn = before[k].clone().invert().multiply(joint.quaternion);
        joint.quaternion.copy(before[k]); // a movement does not set every joint anew
        return turn;
      });
    });
    // and it stays the same as long as the arm is still
    const areStill = arms.flatMap((arm, a) => {
      const isStill = areClose(stretches.map((places) => places[a]));
      return arm.joints.map(() => isStill);
    });
    const flow = (moments, isStill, mean) => (isStill ? steady(moments, mean) : smoothed(moments, loop, FLOWING, mean));
    const addedTo = (k) => added.map((turns) => turns[k]);
    const flowing = joints.map((_, k) => flow(addedTo(k), areStill[k], meanTurn));
    const along = both && flow(reaches, areStill[0], meanNumber);
    return (i) => {
      joints.forEach((joint, k) => joint.quaternion.multiply(flowing[k][i]));
      this.#root.updateMatrixWorld(true);
      if (both) this.#second(along[i]);
    };
  }

  /** How far the weapon turns about its shaft in every moment of a stroke; null in all other movements. */
  #turns(clip, count, show) {
    const { r } = this.#arms;
    const stroke = r.isWhole && this.#strokeOf(clip);
    if (!stroke) return null;
    const hands = Array.from({ length: count }, (_, i) => {
      show(i);
      return r.socket.matrixWorld.clone();
    });
    return turnsOf(hands, { hit: stroke.hit, step: stroke.duration / (count - 1) });
  }

  /** Corrects one moment for itself; returns how far from the right hand the left one holds the shaft. */
  #correct(i, corrections, { both, isLimp, turned }) {
    const { r, l } = this.#arms;
    let reach = both ? this.#along() : 0;
    let turn = new THREE.Quaternion();
    for (const [{ hand, isStrapped }, correction] of corrections) {
      if (correction.isNone) continue;
      const arm = this.#arms[hand];
      const place = arm.grip.add(correction.moves[i]);
      if (isStrapped) {
        arm.lead(place);
        continue;
      }
      const own = turnOf(correction.turns[i]);
      arm.put(place, own);
      if (hand === 'r') turn = own;
    }
    if (turned) {
      const about = new THREE.Quaternion().setFromAxisAngle(r.shaft, turned);
      r.put(r.grip, about);
      turn.premultiply(about);
    }
    if (both) {
      while (Math.abs(reach) > FIST && !l.reaches(this.#onShaft(reach))) reach *= 0.97;
      this.#second(reach, turn);
    }
    if (!isLimp) this.#ease(both, turned);
    return reach;
  }

  /** No wrist is bent further than it can be; the arm with a shield stays as it is. */
  #ease(both, turned) {
    const { r, l } = this.#arms;
    const holding = new Set(this.#things.filter(({ isFlat }) => !isFlat).map(({ hand }) => this.#arms[hand]));
    if (turned) holding.add(r); // what is drawn for a stroke only is none of the things
    for (const arm of holding) arm.ease(arm.socket);
    if (both && l.isWhole) l.ease(r.socket);
  }

  /** How far from the right hand the left one is, along the shaft. */
  #along() {
    const { r, l } = this.#arms;
    return l.grip.sub(r.grip).dot(r.shaft);
  }

  /** A place on the shaft in the right hand. */
  #onShaft(reach) {
    const { r } = this.#arms;
    return r.grip.addScaledVector(r.shaft, reach);
  }

  /** Puts the left hand on the shaft. */
  #second(reach, turn = new THREE.Quaternion()) {
    this.#arms.l.put(this.#onShaft(reach), turn);
  }

  /** What the hand has to give way so that its thing keeps clear of the body, as one flowing movement. */
  #clear({ carrier, isStrapped, points }, count, show, loop) {
    const correction = new Correction(count);
    for (let round = 0; round < ROUNDS; round++) {
      for (let i = 0; i < count; i++) {
        show(i);
        this.#girth.moved();
        this.#push(carrier, points, correction.turns[i], correction.moves[i], isStrapped ? 0 : MOST.turn);
      }
      if (correction.isNone) break;
      if (round < ROUNDS - 1) correction.soften(loop);
    }
    return correction;
  }

  /** Pushes the thing out of the body in one moment: it is moved with the arm, and turned in the hand as far as it may. */
  #push(carrier, points, turn, move, mostTurn) {
    const grip = placeOf(carrier);
    const rest = points.map((p) => p.clone().applyMatrix4(carrier.matrixWorld).sub(grip));
    const [out, at, twist, shift] = Array.from({ length: 4 }, vector);
    for (let step = 0; step < STEPS; step++) {
      const now = turnOf(turn);
      const hand = grip.clone().add(move);
      let [deepest, lever] = [0, YIELDS.lever ** 2];
      twist.set(0, 0, 0);
      shift.set(0, 0, 0);
      for (const p of rest) {
        const arm = p.clone().applyQuaternion(now);
        const deep = this.#girth.depth(at.copy(hand).add(arm), hand, out);
        if (!deep) continue;
        const push = deep + ROOM;
        deepest = Math.max(deepest, deep);
        lever += arm.lengthSq();
        twist.add(arm.clone().cross(out).multiplyScalar(push));
        if (push > shift.length()) shift.copy(out).multiplyScalar(push);
      }
      if (deepest < 0.003) return;
      turn.add(twist.divideScalar(lever)).clampLength(0, mostTurn);
      move.addScaledVector(shift, YIELDS.move).clampLength(0, MOST.move);
    }
  }
}
